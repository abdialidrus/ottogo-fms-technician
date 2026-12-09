import 'dart:async';

import 'package:sqlite3/sqlite3.dart';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import '../domain/synthetic_work_capture.dart';
import '../domain/work_candidate_evidence.dart';
import '../domain/work_candidate_history.dart';
import '../domain/work_candidate_identity.dart';
import '../domain/work_candidate_ports.dart';
import '../domain/work_candidate_payload.dart';
import '../domain/work_candidate_projection.dart';
import '../domain/work_capture_requests.dart';
import '../domain/work_capture_source.dart';
import 'work_candidate_database.dart';
import 'work_draft_fixture_storage.dart';
import 'work_fixture_codec.dart';

final class _Receipt implements CandidateWorkReceipt {
  _Receipt(this.revision);
  @override
  final CandidateWorkRevisionId revision;
  @override
  String toString() => 'CandidateWorkReceipt(redacted)';
}

final class _ProjectionToken implements CandidateWorkProjectionToken {}

final class _PageCursor implements CandidateWorkPageCursor {
  const _PageCursor(this.token, this.offset, this.limit, this.kind, this.state);
  final _ProjectionToken token;
  final int offset, limit;
  final CandidateWorkKind? kind;
  final CandidateWorkState? state;
  @override
  String toString() => 'CandidateWorkPageCursor(redacted)';
}

/// Synthetic, read-publication-only interruption. No database/data passed.
final class WorkFixtureProjectionInterruption implements Exception {
  const WorkFixtureProjectionInterruption();
}

final class _Stop implements Exception {
  const _Stop(this.outcome);
  final CandidateWorkCommitOutcome outcome;
}

/// Deliberately bounded synthetic fault seam. Never receives a database handle,
/// work history, real data or authority. afterCommit is inside the simulated
/// acknowledgement boundary, before the owner learns the transaction result.
enum WorkFixtureCommitPoint { beforeCommit, afterCommit }

/// Explicit fixture interruption, not an arbitrary programming exception.
final class WorkFixtureCommitInterruption implements Exception {
  const WorkFixtureCommitInterruption();
}

final class _PendingWorkCommit {
  const _PendingWorkCommit(this.prior, this.candidate);
  final CandidateWorkHistory? prior;
  final CandidateWorkHistory candidate;
}

/// Sole owner of a fresh fixed-A memory database and exactly one ticket.
/// No external executor, file opener, reopen, real scope or transport.
/// Receipt admission is an in-process fixture, not authorization.
final class SyntheticWorkMemoryOwner implements SyntheticWorkRecordOwner {
  factory SyntheticWorkMemoryOwner({
    required WorkCandidatePartition partition,
    required WorkspaceAdmission admission,
    required WorkspaceTicket ticket,
    required DateTime Function() clock,
    SyntheticWorkObservationSource source = const FixedSyntheticWorkObservationSource(),
    int maxRoots = WorkCandidateLimits.maxRoots,
    int maxLogicalBytes = WorkCandidateLimits.maxStoreBytes,
    void Function(WorkFixtureCommitPoint)? commitProbe,
    void Function()? projectionProbe,
  }) {
    if (partition.binding != WorkCandidatePartition.fixtureBinding ||
        !admission.accepts(ticket, partition.workspace) ||
        maxRoots < 1 || maxRoots > WorkCandidateLimits.maxRoots ||
        maxLogicalBytes < 1 || maxLogicalBytes > WorkCandidateLimits.maxStoreBytes) {
      throw ArgumentError('Invalid synthetic work owner configuration.');
    }
    return SyntheticWorkMemoryOwner._(partition, admission, ticket, clock, source,
      maxRoots, maxLogicalBytes, commitProbe, projectionProbe);
  }

  SyntheticWorkMemoryOwner._(this._partition, this._admission, this._ticket,
      this._clock, SyntheticWorkObservationSource source, this._maxRoots,
      this._maxLogicalBytes, this._commitProbe, this._projectionProbe) : _db = WorkCandidateDatabase.syntheticMemory() {
    _capture = SyntheticWorkCapture(partition: _partition, admission: _admission,
      ticket: _ticket, source: source, clock: _sample,
      isCurrent: (h) => identical(_ledger[h.identity], h));
  }

  final WorkCandidatePartition _partition;
  final WorkspaceAdmission _admission;
  final WorkspaceTicket _ticket;
  final DateTime Function() _clock;
  final int _maxRoots, _maxLogicalBytes;
  final WorkCandidateDatabase _db;
  final void Function(WorkFixtureCommitPoint)? _commitProbe;
  final void Function()? _projectionProbe;
  _ProjectionToken _projection = _ProjectionToken();

  void _invalidateProjection() => _projection = _ProjectionToken();
  late final SyntheticWorkCapture _capture;
  final _ledger = <CandidateWorkId, CandidateWorkHistory>{};
  final _receipts = <CandidateWorkId, _Receipt>{};
  Completer<void>? _operation;
  Future<void>? _closing;
  DateTime? _highWater;
  bool _revoked = false;
  bool _review = false;
  _PendingWorkCommit? _pending;

  bool get _admitted => !_revoked && _admission.accepts(_ticket, _partition.workspace);

  void revoke() {
    _revoked = true;
    _invalidateProjection();
    _receipts.clear();
    _capture.revoke();
  }

  /// Revoke synchronously; drain the single admitted operation before close.
  /// A nonsettling source blocks close. Never force-close an active transaction.
  Future<void> close() {
    revoke();
    return _closing ??= _drainAndClose();
  }

  Future<void> _drainAndClose() async {
    final operation = _operation;
    if (operation != null) await operation.future;
    await _db.close();
    _ledger.clear();
    _pending = null;
  }

  void _guard() {
    if (!_admitted) throw const _Stop(CandidateWorkCommitOutcome.denied);
    if (_review) throw const _Stop(CandidateWorkCommitOutcome.requiresReview);
  }

  void _latchReview() {
    _review = true;
    _invalidateProjection();
    _receipts.clear();
  }

  DateTime _sample() {
    _guard();
    final DateTime at;
    try {
      at = _clock();
    } on Object {
      _latchReview();
      throw const _Stop(CandidateWorkCommitOutcome.requiresReview);
    }
    _guard();
    if (!at.isUtc || (_highWater != null && at.isBefore(_highWater!))) {
      _latchReview();
      throw const _Stop(CandidateWorkCommitOutcome.requiresReview);
    }
    _highWater = at;
    return at;
  }

  /// All operations (including receipt reads) share the same busy gate.
  /// A denied caller cannot infer whether a work exists or the owner is busy.
  Future<Result<T>> _exclusive<T>(WorkspaceTicket ticket, WorkCandidatePartition partition,
      Result<T> Function(CandidateWorkCommitOutcome) reject,
      Future<Result<T>> Function() action,
      {Result<T> Function(Result<T>)? onLost, bool recovery = false}) async {
    if (!identical(ticket, _ticket) || !_admitted || partition != _partition) {
      return reject(CandidateWorkCommitOutcome.denied);
    }
    if (_review) return reject(CandidateWorkCommitOutcome.requiresReview);
    if (_operation != null) return reject(CandidateWorkCommitOutcome.busy);
    if (_pending != null && !recovery) return reject(CandidateWorkCommitOutcome.requiresReview);
    final operation = Completer<void>();
    _operation = operation;
    try {
      _sample();
      final result = await action();
      if (!_admitted) {
        _invalidateProjection();
        _receipts.clear();
        return onLost?.call(result) ?? reject(CandidateWorkCommitOutcome.denied);
      }
      return result;
    } on _Stop catch (stop) {
      return reject(_admitted ? stop.outcome : CandidateWorkCommitOutcome.denied);
    } on FormatException {
      _latchReview();
      return reject(_admitted ? CandidateWorkCommitOutcome.requiresReview : CandidateWorkCommitOutcome.denied);
    } on SqliteException {
      // Could include a commit/rollback failure. Never assert safe retry.
      _latchReview();
      return reject(_admitted ? CandidateWorkCommitOutcome.requiresReview : CandidateWorkCommitOutcome.denied);
    } on Object {
      // Unexpected programming faults stay errors, not routine failures.
      _latchReview();
      if (!_admitted) return reject(CandidateWorkCommitOutcome.denied);
      rethrow;
    } finally {
      _operation = null;
      operation.complete();
    }
  }

  Future<Result<CandidateWorkCommitOutcome>> _mutate(
      WorkspaceTicket ticket, CandidateWorkId id,
      Future<Result<CandidateWorkCommitOutcome>> Function() action) =>
      _exclusive<CandidateWorkCommitOutcome>(ticket, id.partition, (outcome) => Result.ok(outcome), action,
        onLost: (result) => Result.ok(result is Ok<CandidateWorkCommitOutcome> &&
          (result.value == CandidateWorkCommitOutcome.committedCurrent ||
           result.value == CandidateWorkCommitOutcome.committedHidden)
          ? CandidateWorkCommitOutcome.committedHidden : CandidateWorkCommitOutcome.denied));

  static Result<CandidateWorkReceipt?> _readReject(CandidateWorkCommitOutcome outcome) =>
      Result.error(switch (outcome) {
        CandidateWorkCommitOutcome.denied => const AuthorizationFailure(),
        CandidateWorkCommitOutcome.busy => const InvalidOperationFailure(),
        _ => const StorageFailure(),
      });

  Future<void> _checkInventory() async {
    await WorkDraftFixtureStorage.requireBinding(_db, _partition, _guard);
    await WorkDraftFixtureStorage.requireInventory(_db, _ledger, _guard);
  }

  Future<void> _checkCurrent(CandidateWorkId id, CandidateWorkHistory? expected) async {
    final CandidateWorkHistory? actual;
    try {
      actual = await WorkDraftFixtureStorage.readCurrent(_db, id, _guard);
    } on ArgumentError {
      // Invalid persisted domain values are not invalid caller intent.
      WorkFixtureCodec.invalid();
    }
    _guard();
    if (expected == null) {
      if (actual != null) WorkFixtureCodec.invalid();
    } else {
      if (actual == null) WorkFixtureCodec.invalid();
      WorkFixtureCodec.requireEquivalent(expected, actual);
    }
  }

  Future<void> _checkBefore(CandidateWorkId id, CandidateWorkHistory? expected) =>
      _db.transaction(() async {
        await _checkInventory();
        await _checkCurrent(id, expected);
        _sample();
      });

  CandidateWorkHistory _admitRevision(CandidateWorkRevisionId expected,
      CandidateWorkRevisionId next, CandidateWorkReadToken? receipt) {
    final original = _ledger[expected.work];
    final token = _receipts[expected.work];
    if (original == null || token == null || !identical(token, receipt) ||
        original.current.identity != expected ||
        original.current.state != CandidateWorkState.draft ||
        original.revisions.any((r) => r.identity == next)) {
      throw const _Stop(CandidateWorkCommitOutcome.staleRevision);
    }
    return original;
  }

  void _budget(CandidateWorkHistory next, CandidateWorkHistory? prior) {
    _guard();
    final roots = _ledger.length + (prior == null ? 1 : 0);
    final total = _ledger.values.fold<int>(0, (sum, h) => sum + h.logicalBytes) -
        (prior?.logicalBytes ?? 0) + next.logicalBytes;
    if (roots > _maxRoots || total > _maxLogicalBytes) {
      throw const _Stop(CandidateWorkCommitOutcome.invalidIntent);
    }
  }

  CandidateWorkHistory _intent(CandidateWorkHistory Function() build) {
    try {
      return build();
    } on ArgumentError {
      throw const _Stop(CandidateWorkCommitOutcome.invalidIntent);
    }
  }

  void _checkRequestTime(DateTime requested, CandidateWorkHistory? prior) {
    final now = _sample();
    if (requested.isAfter(now) ||
        (prior != null && requested.isBefore(prior.current.recordedAt))) {
      throw const _Stop(CandidateWorkCommitOutcome.invalidIntent);
    }
  }

  /// Independent expected history remains unchanged until a known commit.
  /// Recheck admission and semantic state in the actual write transaction,
  /// insert candidate, validate whole history and counts, pointer last.
  Future<Result<CandidateWorkCommitOutcome>> _commit(CandidateWorkHistory next,
      CandidateWorkHistory? prior) async {
    _guard();
    _budget(next, prior);
    try {
      await _writeCandidate(next, prior);
    } on WorkFixtureCommitInterruption {
      if (_pending == null) rethrow;
      _invalidateProjection();
      _receipts.clear();
      return const Result.ok(CandidateWorkCommitOutcome.requiresReview);
    }
    // Actual SQLite exceptions propagate to the hard-review boundary.
    // We cannot establish autocommit/connection safety after native failure.
    // If the candidate was verified, retain it privately until close.
    // Known commit, even when admission was lost while commit completed.
    _ledger[next.identity] = next;
    _invalidateProjection();
    _pending = null;
    if (!_admitted) {
      _receipts.clear();
      return const Result.ok(CandidateWorkCommitOutcome.committedHidden);
    }
    _receipts[next.identity] = _Receipt(next.current.identity);
    return const Result.ok(CandidateWorkCommitOutcome.committedCurrent);
  }

  Future<void> _writeCandidate(CandidateWorkHistory next,
      CandidateWorkHistory? prior) async {
    await _db.transaction(() async {
      await _checkInventory();
      await _checkCurrent(next.identity, prior);
      if (prior == null) {
        await WorkDraftFixtureStorage.insertRoot(_db, next, _guard);
      }
      await WorkDraftFixtureStorage.insertRevision(_db, next, _guard);
      final CandidateWorkHistory rebuilt;
      try {
        rebuilt = await WorkDraftFixtureStorage.reconstruct(_db, next.identity, _guard);
      } on ArgumentError {
        WorkFixtureCodec.invalid();
      }
      WorkFixtureCodec.requireEquivalent(next, rebuilt);
      // Pointer is the last write. Verify the resulting inventory and pointer.
      await WorkDraftFixtureStorage.switchPointer(_db, next, prior?.current.identity, _guard);
      await WorkDraftFixtureStorage.requireInventory(_db,
        {..._ledger, next.identity: next}, _guard);
      await _checkCurrent(next.identity, next);
      _sample();
      // Preserve exact evidence before crossing the commit acknowledgement
      // boundary. No candidate can be replaced by a later request.
      _pending = _PendingWorkCommit(prior, next);
      _commitProbe?.call(WorkFixtureCommitPoint.beforeCommit);
      _sample();
    });
    // This seam models acknowledgement loss, not an actual SQLite crash.
    _commitProbe?.call(WorkFixtureCommitPoint.afterCommit);
  }

  static Result<CandidateWorkRecoveryOutcome> _recoveryReject(CandidateWorkCommitOutcome outcome) =>
      Result.ok(switch (outcome) {
        CandidateWorkCommitOutcome.denied => CandidateWorkRecoveryOutcome.denied,
        CandidateWorkCommitOutcome.busy => CandidateWorkRecoveryOutcome.busy,
        _ => CandidateWorkRecoveryOutcome.requiresReview,
      });

  /// Explicitly inspect the exact pending candidate. Hard clock, programming
  /// and integrity faults are not cleared by this path. No SQL write or retry.
  @override
  Future<Result<CandidateWorkRecoveryOutcome>> reconcileCommit(
      WorkspaceTicket ticket, CandidateWorkRevisionId candidate) =>
      _exclusive<CandidateWorkRecoveryOutcome>(ticket, candidate.work.partition, _recoveryReject, () async {
        final pending = _pending;
        if (pending == null) return const Result.ok(CandidateWorkRecoveryOutcome.noPending);
        if (pending.candidate.current.identity != candidate) {
          return const Result.ok(CandidateWorkRecoveryOutcome.wrongCandidate);
        }
        if (!identical(_ledger[candidate.work], pending.prior)) WorkFixtureCodec.invalid();
        final match = await _db.transaction(() async {
          final verified = await WorkDraftFixtureStorage.inspectCommit(
            _db, _partition, _ledger, pending.candidate, _guard);
          _sample();
          return verified;
        });
        _guard();
        if (!identical(_pending, pending)) WorkFixtureCodec.invalid();
        if (match == WorkFixtureCommitMatch.candidate) {
          _ledger[candidate.work] = pending.candidate;
        }
        // Unknown outcomes invalidate all issued receipts. Reissue only after
        // a complete store inspection; old receipt objects never regain authority.
        _receipts.clear();
        for (final h in _ledger.values) {
          _receipts[h.identity] = _Receipt(h.current.identity);
        }
        _invalidateProjection();
        _pending = null;
        return Result.ok(match == WorkFixtureCommitMatch.candidate
          ? CandidateWorkRecoveryOutcome.candidateVerified
          : CandidateWorkRecoveryOutcome.priorVerified);
      }, recovery: true);

  @override
  CandidateWorkProjectionStatus projectionStatus(WorkspaceTicket ticket,
      WorkCandidatePartition partition, CandidateWorkProjectionToken token) {
    if (!identical(ticket, _ticket) || !_admitted || partition != _partition) {
      return CandidateWorkProjectionStatus.denied;
    }
    if (_review || _pending != null) return CandidateWorkProjectionStatus.requiresReview;
    if (_operation != null) return CandidateWorkProjectionStatus.busy;
    return identical(token, _projection)
        ? CandidateWorkProjectionStatus.current : CandidateWorkProjectionStatus.stale;
  }

  static Result<T> _projectionReject<T>(CandidateWorkCommitOutcome outcome) =>
      Result.error(switch (outcome) {
        CandidateWorkCommitOutcome.denied => const AuthorizationFailure(),
        CandidateWorkCommitOutcome.busy => const InvalidOperationFailure(),
        _ => const StorageFailure(),
      });

  /// Build only after semantic readback in the exclusive owner. An explicit
  /// fixture publication failure invalidates cached projections without
  /// rewriting the independently known commit outcome or its receipt.
  Future<Result<T>> _project<T>(WorkspaceTicket ticket, WorkCandidatePartition partition,
      Future<Result<T>> Function() read) =>
      _exclusive<T>(ticket, partition, _projectionReject<T>, () async {
        final result = await read();
        _guard();
        if (result is Err<T>) return result;
        try {
          _projectionProbe?.call();
        } on WorkFixtureProjectionInterruption {
          _invalidateProjection();
          return Result<T>.error(const StorageFailure());
        }
        _sample();
        return result;
      });

  @override
  Future<Result<CandidateWorkPage>> listWork(WorkspaceTicket ticket,
      WorkCandidatePartition partition, CandidateWorkListRequest request) =>
      _project<CandidateWorkPage>(ticket, partition, () async {
        final cursor = request.cursor;
        var offset = 0;
        if (cursor != null) {
          if (cursor is! _PageCursor || !identical(cursor.token, _projection) ||
              cursor.limit != request.limit || cursor.kind != request.kind ||
              cursor.state != request.state) {
            return const Result.error(ConflictFailure());
          }
          offset = cursor.offset;
        }
        // Verify all roots, including those filtered out, before page publication.
        // Bounded by fixture store/history budgets; not production paging performance.
        await _db.transaction(() async {
          await _checkInventory();
          for (final entry in _ledger.entries) {
            await _checkCurrent(entry.key, entry.value);
          }
          _sample();
        });
        _guard();
        final rows = _ledger.values.map((h) => h.current).where((r) =>
          (request.kind == null || r.payload.kind == request.kind) &&
          (request.state == null || r.state == request.state)).toList()
          ..sort((a, b) {
            final time = b.recordedAt.compareTo(a.recordedAt);
            return time != 0 ? time : a.identity.work.value.compareTo(b.identity.work.value);
          });
        if (offset < 0 || offset > rows.length) WorkFixtureCodec.invalid();
        final end = offset + request.limit;
        final page = rows.skip(offset).take(request.limit).map(CandidateWorkSummary.fromRevision);
        final next = end < rows.length
            ? _PageCursor(_projection, end, request.limit, request.kind, request.state) : null;
        return Result.ok(CandidateWorkPage(token: _projection, items: page, nextCursor: next));
      });

  @override
  Future<Result<CandidateWorkDetailRead>> readWork(WorkspaceTicket ticket,
      CandidateWorkId id, {CandidateWorkRevisionId? revision}) {
    // Reject cross-root/partition selectors before reading owner state.
    if (revision != null && revision.work != id) {
      return Future.value(const Result.error(AuthorizationFailure()));
    }
    return _project<CandidateWorkDetailRead>(ticket, id.partition, () async {
        final expected = _ledger[id];
        await _checkBefore(id, expected);
        _guard();
        if (expected == null) return Result.ok(CandidateWorkDetailRead(token: _projection, detail: null));
        final selectedId = revision ?? expected.current.identity;
        CandidateWorkRevision? selected;
        for (final retained in expected.revisions) {
          if (retained.identity == selectedId) {
            selected = retained;
            break;
          }
        }
        if (selected == null) return Result.ok(CandidateWorkDetailRead(token: _projection, detail: null));
        final reviews = <CandidateWorkEvidenceReview>[];
        final introduced = <String, CandidateWorkRevisionId>{};
        for (final retained in expected.revisions) {
          for (final key in retained.evidence.keys) {
            introduced.putIfAbsent(key, () => retained.identity);
          }
          if (retained.identity == selected.identity) break;
        }
        for (final e in selected.evidence.entries) {
          final first = introduced[e.key];
          if (first == null) WorkFixtureCodec.invalid();
          reviews.add(CandidateWorkEvidenceReview(evidence: e.value, introducedIn: first));
        }
        final current = expected.current.identity;
        final receipt = _receipts[id];
        if (receipt == null || receipt.revision != current) WorkFixtureCodec.invalid();
        return Result.ok(CandidateWorkDetailRead(token: _projection,
          detail: CandidateWorkDetail(token: _projection, revision: selected,
            currentRevision: current, currentReceipt: selected.identity == current ? receipt : null,
            evidence: reviews)));
      });
  }

  @override
  Future<Result<CandidateWorkReceipt?>> readReceipt(
      WorkspaceTicket ticket, CandidateWorkId id) =>
      _exclusive<CandidateWorkReceipt?>(ticket, id.partition, _readReject, () async {
        final expected = _ledger[id];
        await _checkBefore(id, expected);
        _guard();
        final receipt = _receipts[id];
        if ((expected == null) != (receipt == null) ||
            (expected != null && receipt?.revision != expected.current.identity)) {
          WorkFixtureCodec.invalid();
        }
        return Result.ok(receipt);
      });

  @override
  Future<Result<CandidateWorkCommitOutcome>> createDraft(
      WorkspaceTicket ticket, CreateCandidateWork request) =>
      _mutate(ticket, request.initial.work, () async {
        final prior = _ledger[request.initial.work];
        await _checkBefore(request.initial.work, prior);
        if (prior != null) return const Result.ok(CandidateWorkCommitOutcome.alreadyExists);
        _checkRequestTime(request.recordedAt, null);
        final next = _intent(() => CandidateWorkHistory.start(initial: request.initial,
          recordedAt: request.recordedAt, payload: request.payload, evidence: const []));
        return _commit(next, null);
      });

  @override
  Future<Result<CandidateWorkCommitOutcome>> changeDraft(
      WorkspaceTicket ticket, EditCandidateWork change,
      {required CandidateWorkReadToken? receipt}) =>
      _mutate(ticket, change.expected.work, () async {
        final prior = _admitRevision(change.expected, change.next, receipt);
        await _checkBefore(prior.identity, prior);
        _checkRequestTime(change.recordedAt, prior);
        final next = _intent(() => prior.apply(SaveCandidateWork(expected: change.expected,
          next: change.next, recordedAt: change.recordedAt, payload: change.payload,
          appendEvidence: const [])));
        return _commit(next, prior);
      });

  /// Exact logical budget estimate from the closed catalog and manual literals
  /// before any source call. No timestamp-dependent byte contribution.
  CandidateWorkHistory _preview(CandidateWorkHistory prior,
      CaptureCandidateWorkEvidence command, DateTime at) {
    return _intent(() {
      final additions = <WorkEvidence>[];
      for (final item in command.items) {
        switch (item) {
          case CaptureManualWorkEvidence m:
            additions.add(ManualWorkEvidence(partition: _partition, evidenceId: m.evidenceId,
              capturedAt: at, namespace: m.namespace, literal: m.literal));
          case CapturePinnedWorkEvidence p:
            additions.add(WorkFixtureCatalog.evidence(WorkCaptureObservationRequest(
              command: command, item: p, observedAt: at)));
        }
      }
      return prior.apply(SaveCandidateWork(expected: command.expected, next: command.next,
        recordedAt: at, payload: prior.current.payload, appendEvidence: additions));
    });
  }

  @override
  Future<Result<CandidateWorkCommitOutcome>> captureEvidence(WorkspaceTicket ticket,
      CaptureCandidateWorkEvidence command, {required CandidateWorkReadToken? receipt}) =>
      _mutate(ticket, command.expected.work, () async {
        final prior = _admitRevision(command.expected, command.next, receipt);
        await _checkBefore(prior.identity, prior);
        final preview = _preview(prior, command, _sample());
        _budget(preview, prior);
        final staged = await _capture.stage(ticket, prior, command);
        _guard();
        if (staged is Err<StagedWorkCapture>) {
          if (staged.failure is SecurityFailure) {
            _latchReview();
            return const Result.ok(CandidateWorkCommitOutcome.requiresReview);
          }
          return Result.error(staged.failure);
        }
        final value = (staged as Ok<StagedWorkCapture>).value;
        if (!identical(value.original, prior) || !identical(value.command, command) ||
            value.candidate.logicalBytes != preview.logicalBytes ||
            value.candidate.current.identity != command.next) {
          WorkFixtureCodec.invalid();
        }
        return _commit(value.candidate, prior);
      });

  @override
  Future<Result<CandidateWorkCommitOutcome>> completeLocally(WorkspaceTicket ticket,
      CompleteCandidateWork change, {required CandidateWorkReadToken? receipt}) =>
      _mutate(ticket, change.expected.work, () async {
        final prior = _admitRevision(change.expected, change.next, receipt);
        await _checkBefore(prior.identity, prior);
        _checkRequestTime(change.recordedAt, prior);
        // The owner always supplies the fixed policy. The caller only supplies
        // the explicit review flag and the exact draft/next identities.
        final next = _intent(() => prior.apply(CompleteCandidateWork(
          expected: change.expected, next: change.next, recordedAt: change.recordedAt,
          policy: const SyntheticWorkCompletionPolicy(),
          unverifiedEvidenceReviewed: change.unverifiedEvidenceReviewed)));
        return _commit(next, prior);
      });
}
