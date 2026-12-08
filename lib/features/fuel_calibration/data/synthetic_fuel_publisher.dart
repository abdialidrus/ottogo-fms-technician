import 'dart:async';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import '../domain/fuel_candidate_draft.dart';
import '../domain/fuel_candidate_ports.dart';
import '../domain/fuel_candidate_review.dart';
import '../domain/fuel_candidate_snapshot.dart';
import '../domain/fuel_stage_observations.dart';
import '../domain/synthetic_fuel_staged_refresh.dart';
import 'fuel_candidate_database.dart';
import 'fuel_fixture_storage.dart';
import 'fuel_draft_fixture_storage.dart';

enum FuelFixtureCloseOutcome { closed, closedRequiresReview, closeUnconfirmed }

/// Only metadata leaves this owner at E. F must pin the original internally
/// and revalidate freshness and current admission before any draft creation.
final class FuelSnapshotReceipt implements FuelSnapshotReadToken {
  FuelSnapshotReceipt._(this._snapshot);
  final FuelCandidateSnapshot _snapshot;
  FuelSnapshotIdentity get identity => _snapshot.identity;
  FuelSnapshotManifest get manifest => _snapshot.manifest;
  bool get isEmpty => _snapshot.isEmpty;
  bool get vehicleActive => _snapshot.vehicle.active;
  bool get calibrationActive => _snapshot.master.active;
  @override
  String toString() => 'FuelSnapshotReceipt(redacted)';
}

/// Reconstructed local history metadata, not a server acknowledgement.
final class FuelDraftReceipt implements FuelDraftReadToken {
  FuelDraftReceipt._(this._history, this._latest);
  final FuelDraftHistory _history;
  final FuelCandidateSnapshot _latest;
  FuelSnapshotManifest get originalManifest => _history.original.manifest;
  FuelSnapshotManifest get latestManifest => _latest.manifest;
  FuelDraftIdentity get identity => _history.identity;
  FuelSnapshotIdentity get originalIdentity => _history.original.identity;
  FuelRevisionIdentity get revision => _history.current.identity;
  int get revisionCount => _history.revisions.length;
  int get editCount => _history.current.edits.length;
  int get retiredCount => _history.current.usedIds.values.where((e) => e.retired).length;
  @override
  String toString() => 'FuelDraftReceipt(redacted)';
}

enum FuelDraftProjectionStatus { denied, unavailableObservation, unknownFreshness, stale, observed }

/// Minimal working-copy projection, not a dispatch or persistent recovery grant.
final class FuelDraftView {
  FuelDraftView._(FuelDraftHistory history, this.evaluatedAt)
    : revision = history.current.identity, original = history.original.manifest,
      tankCapacityL = history.original.master.tankCapacityL,
      originalPoints = List.unmodifiable(history.original.points.values),
      edits = List.unmodifiable(history.current.edits.values);
  final FuelRevisionIdentity revision;
  final DateTime evaluatedAt;
  final FuelSnapshotManifest original;
  final double tankCapacityL;
  final List<FuelCandidatePoint> originalPoints;
  final List<FuelLocalEdit> edits;
  @override
  String toString() => 'FuelDraftView(redacted)';
}

final class FuelDraftProjection {
  const FuelDraftProjection._(this.status, [this.view]);
  final FuelDraftProjectionStatus status;
  final FuelDraftView? view;
}

final class FuelReviewProjection {
  const FuelReviewProjection._(this.status, [this.evidence, this.evaluatedAt]);
  final FuelDraftProjectionStatus status;
  final FuelDraftReviewEvidence? evidence;
  final DateTime? evaluatedAt;
}

final class FuelSnapshotAudit {
  const FuelSnapshotAudit({required this.activeGeneration,
    required this.generationCount, required this.pointCount, required this.groupCount});
  final String? activeGeneration;
  final int generationCount, pointCount, groupCount;
  @override
  String toString() => 'FuelSnapshotAudit(redacted)';
}

final class _Revoked implements Exception {
  const _Revoked();
}

final class _ClockUncertain implements Exception {
  const _ClockUncertain();
}

/// Sole owner of a fabricated memory database. No external executor or
/// arbitrary snapshot input. Test barriers must settle and must not await
/// the owner's drain or perform storage side effects.
final class SyntheticFuelPublisher implements SyntheticFuelSnapshotPublicationOwner, SyntheticFuelDraftOwner {
  SyntheticFuelPublisher({
    required SyntheticFuelObservationSource source,
    required DateTime Function() clock,
    Future<void> Function()? beforePointerForTest,
    Future<void> Function()? afterCommitForTest,
    Future<void> Function()? beforeReadReturnForTest,
    Duration? fixtureMaximumAge,
  }) : _source = source, _clock = clock,
       _beforePointer = beforePointerForTest, _afterCommit = afterCommitForTest,
       _beforeReadReturn = beforeReadReturnForTest,
       _fixtureMaximumAge = fixtureMaximumAge,
       _db = FuelCandidateDatabase.syntheticMemory();

  final SyntheticFuelObservationSource _source;
  final DateTime Function() _clock;
  final Future<void> Function()? _beforePointer, _afterCommit, _beforeReadReturn;
  final FuelCandidateDatabase _db;
  final Duration? _fixtureMaximumAge;
  final _admission = WorkspaceAdmission();
  FuelCandidatePartition? _partition;
  SyntheticFuelStagedRefresh? _refresh;
  FuelSnapshotReceipt? _receipt;
  FuelDraftReceipt? _draftReceipt;
  // Bounded in-memory uncertainty markers; a failed attempt never renews
  // a retained observation. Clear only on an acknowledged same-target refresh.
  static const _maxUnconfirmedTargets = 256;
  final _unconfirmedTargets = <FuelCandidateTarget>{};
  Completer<void>? _pending;
  Future<FuelFixtureCloseOutcome>? _close;
  DateTime? _highWater;
  bool _clockUncertain = false;
  bool _admissionFaulted = false;
  bool _reviewRequired = false;
  bool _closing = false;

  bool get admissionFaulted => _admissionFaulted;
  bool get reviewRequired => _reviewRequired;

  WorkspaceTicket? activate(FuelCandidatePartition partition) {
    if (_pending != null || _closing || _reviewRequired || _admissionFaulted ||
        partition.binding != FuelCandidateDatabase.fixtureBinding) return null;
    _invalidateReceipts();
    _partition = partition;
    return _admission.activate(partition.workspace);
  }

  bool _current(WorkspaceTicket ticket, FuelCandidatePartition partition) =>
      !_closing && !_reviewRequired && !_admissionFaulted &&
      _partition == partition && _admission.accepts(ticket, partition.workspace);

  void _guard(WorkspaceTicket ticket, FuelCandidatePartition partition) {
    if (!_current(ticket, partition)) throw const _Revoked();
  }

  void _invalidateReceipts() {
    _receipt = null;
    _draftReceipt = null;
  }

  void revoke() {
    _invalidateReceipts();
    _admission.invalidate();
    _partition = null;
    _refresh?.revoke();
  }

  void _blockAdmission() {
    _admissionFaulted = true;
    revoke();
  }

  static bool _blocksAdmission(Failure failure) =>
      failure is AuthenticationFailure || failure is AuthorizationFailure ||
      failure is InactiveAccountFailure || failure is AuthServiceFailure ||
      failure is SecurityFailure || failure is InvalidResponseFailure ||
      failure is StorageFailure ||
      (failure is ClientFailure && (failure.statusCode == 401 || failure.statusCode == 403));

  DateTime _observe(WorkspaceTicket ticket, FuelCandidatePartition partition) {
    _guard(ticket, partition);
    final now = _clock();
    _guard(ticket, partition);
    if (!now.isUtc || (_highWater != null && now.isBefore(_highWater!))) {
      _clockUncertain = true;
    }
    if (_clockUncertain) throw const _ClockUncertain();
    _highWater = now;
    return now;
  }

  @override
  Future<Result<FuelSnapshotPublicationOutcome>> refreshAndPublish(
    WorkspaceTicket ticket, FuelSnapshotPublicationRequest request,
  ) async {
    final next = request.next;
    final partition = next.target.partition;
    if (!_current(ticket, partition)) return const Result.ok(FuelSnapshotPublicationOutcome.denied);
    if (_pending != null) return const Result.ok(FuelSnapshotPublicationOutcome.busy);
    if (!_unconfirmedTargets.contains(next.target) &&
        _unconfirmedTargets.length >= _maxUnconfirmedTargets) {
      _blockAdmission();
      return const Result.error(InvalidOperationFailure());
    }
    _unconfirmedTargets.add(next.target);
    _invalidateReceipts();
    final settled = Completer<void>();
    _pending = settled;
    var transactionStarted = false;
    void guard() => _guard(ticket, partition);
    try {
      final refresh = SyntheticFuelStagedRefresh(partition: partition,
        admission: _admission, ticket: ticket, source: _source,
        clock: () => _observe(ticket, partition));
      _refresh = refresh;
      final staged = await refresh.stage(next);
      _refresh = null;
      if (!_current(ticket, partition)) return const Result.ok(FuelSnapshotPublicationOutcome.denied);
      if (staged is Err<FuelCandidateSnapshot>) {
        final failure = staged.failure;
        if (_blocksAdmission(failure)) _blockAdmission();
        return Result.error(failure);
      }
      final snapshot = (staged as Ok<FuelCandidateSnapshot>).value;
      if (snapshot.identity != next) {
        _blockAdmission();
        return const Result.error(InvalidResponseFailure());
      }
      transactionStarted = true;
      final outcome = await _db.transaction(() async {
        guard();
        await FuelFixtureStorage.requireBinding(_db, partition, guard);
        final previous = await FuelFixtureStorage.pointer(_db, next.target, guard);
        if (previous == null) {
          await FuelFixtureStorage.requireAbsent(_db, next.target, guard);
        } else {
          await FuelFixtureStorage.reconstruct(_db,
            FuelSnapshotIdentity(target: next.target, generationId: previous), guard);
        }
        guard();
        if (previous != request.expectedPrevious?.generationId ||
            await FuelFixtureStorage.exists(_db, next, guard)) {
          guard();
          return FuelSnapshotPublicationOutcome.previousMismatch;
        }
        guard();
        await FuelFixtureStorage.insertSnapshot(_db, snapshot, guard);
        final readback = await FuelFixtureStorage.reconstruct(_db, next, guard);
        FuelFixtureStorage.requireEquivalent(snapshot, readback);
        guard();
        await _beforePointer?.call();
        guard();
        await FuelFixtureStorage.switchPointer(_db, next, previous, guard);
        guard();
        return FuelSnapshotPublicationOutcome.committedCurrent;
      });
      if (outcome == FuelSnapshotPublicationOutcome.previousMismatch) {
        return Result.ok(_current(ticket, partition) ? outcome : FuelSnapshotPublicationOutcome.denied);
      }
      await _afterCommit?.call();
      _unconfirmedTargets.remove(next.target);
      return Result.ok(_current(ticket, partition) ? FuelSnapshotPublicationOutcome.committedCurrent
          : FuelSnapshotPublicationOutcome.committedHidden);
    } on _ClockUncertain {
      if (!_current(ticket, partition)) return const Result.ok(FuelSnapshotPublicationOutcome.denied);
      _blockAdmission();
      return const Result.error(SecurityFailure());
    } on Object {
      if (!transactionStarted) {
        if (!_current(ticket, partition)) return const Result.ok(FuelSnapshotPublicationOutcome.denied);
        _blockAdmission();
        rethrow;
      }
      // No assumption that even a deliberate abort rolled back safely.
      _reviewRequired = true;
      revoke();
      return const Result.ok(FuelSnapshotPublicationOutcome.requiresReview);
    } finally {
      _refresh = null;
      _pending = null;
      settled.complete();
    }
  }

  Future<FuelCandidateSnapshot?> _readPinned(FuelCandidateTarget target, void Function() guard) async {
    final id = await FuelFixtureStorage.pointer(_db, target, guard);
    if (id == null) {
      await FuelFixtureStorage.requireAbsent(_db, target, guard);
      guard();
      return null;
    }
    return FuelFixtureStorage.reconstruct(_db,
      FuelSnapshotIdentity(target: target, generationId: id), guard);
  }

  /// Ok(null) is confirmed absence. Empty observed points have a receipt.
  /// This is metadata only, not a freshness grant or operational read.
  Future<Result<FuelSnapshotReceipt?>> readActive(WorkspaceTicket ticket,
    FuelCandidateTarget target,
  ) async {
    final partition = target.partition;
    if (_reviewRequired) return const Result.error(StorageFailure());
    if (!_current(ticket, partition)) return const Result.error(AuthorizationFailure());
    if (_pending != null) return const Result.error(InvalidOperationFailure());
    _invalidateReceipts();
    final settled = Completer<void>();
    _pending = settled;
    void guard() => _guard(ticket, partition);
    try {
      final snapshot = await _db.transaction(() async {
        guard();
        await FuelFixtureStorage.requireBinding(_db, partition, guard);
        return _readPinned(target, guard);
      });
      guard();
      await _beforeReadReturn?.call();
      guard();
      if (snapshot == null) return const Result.ok(null);
      final receipt = FuelSnapshotReceipt._(snapshot);
      _receipt = receipt;
      return Result.ok(receipt);
    } on _Revoked {
      return const Result.error(CancelledFailure());
    } on Object {
      _reviewRequired = true;
      revoke();
      return const Result.error(StorageFailure());
    } finally {
      _pending = null;
      settled.complete();
    }
  }

  /// Receipt identity only; does not grant draft eligibility or freshness.
  bool isCurrentReceipt(WorkspaceTicket ticket, FuelSnapshotReceipt receipt) =>
      _pending == null && identical(receipt, _receipt) &&
      _current(ticket, receipt.identity.target.partition);

  bool isCurrentDraftReceipt(WorkspaceTicket ticket, FuelDraftReceipt receipt) =>
      _pending == null && identical(receipt, _draftReceipt) &&
      _current(ticket, receipt.identity.target.partition);

  /// Rehearse recovery by reading the original and every persisted revision.
  /// Historical edits are not expired or removed by a newer observation.
  Future<Result<FuelDraftReceipt?>> readDraft(WorkspaceTicket ticket,
    FuelCandidateTarget target,
  ) async {
    final partition = target.partition;
    if (_reviewRequired) return const Result.error(StorageFailure());
    if (!_current(ticket, partition)) return const Result.error(AuthorizationFailure());
    if (_pending != null) return const Result.error(InvalidOperationFailure());
    _invalidateReceipts();
    final settled = Completer<void>();
    _pending = settled;
    void guard() => _guard(ticket, partition);
    try {
      final pair = await _db.transaction(() async {
        guard();
        await FuelFixtureStorage.requireBinding(_db, partition, guard);
        final latest = await _readPinned(target, guard);
        guard();
        final value = await FuelDraftFixtureStorage.readCurrent(_db, target, guard);
        guard();
        if (value == null) return null;
        if (latest == null) FuelFixtureStorage.invalid();
        return (value, latest);
      });
      guard();
      await _beforeReadReturn?.call();
      guard();
      if (pair == null) return const Result.ok(null);
      final receipt = FuelDraftReceipt._(pair.$1, pair.$2);
      _draftReceipt = receipt;
      return Result.ok(receipt);
    } on _Revoked {
      return const Result.error(CancelledFailure());
    } on Object {
      _reviewRequired = true;
      revoke();
      return const Result.error(StorageFailure());
    } finally {
      _pending = null;
      settled.complete();
    }
  }

  /// Both observations were reconstructed together in one read transaction.
  /// Sample once, protect against reentrant clock callbacks, and never expose
  /// measurements or conflict evidence from a superseded receipt.
  (FuelObservationFreshness, FuelObservationFreshness, DateTime) _ages(
    WorkspaceTicket ticket, FuelDraftReceipt receipt,
  ) {
    final now = _observe(ticket, receipt.identity.target.partition);
    if (now.isBefore(receipt.originalManifest.observedThrough) ||
        now.isBefore(receipt.latestManifest.observedThrough)) {
      _clockUncertain = true;
      throw const _ClockUncertain();
    }
    return (
      FuelObservationFreshnessPolicy.evaluate(receipt.originalManifest,
        now: now, maximumAge: _fixtureMaximumAge),
      FuelObservationFreshnessPolicy.evaluate(receipt.latestManifest,
        now: now, maximumAge: _fixtureMaximumAge),
      now,
    );
  }

  /// Freshness is checked at each call. Old original measurements remain
  /// stored, but this fixture withholds the working-copy view if either
  /// observation is stale or unknown.
  FuelDraftProjection projectDraft(WorkspaceTicket ticket, FuelDraftReceipt receipt) {
    if (!isCurrentDraftReceipt(ticket, receipt)) {
      return const FuelDraftProjection._(FuelDraftProjectionStatus.denied);
    }
    if (_unconfirmedTargets.contains(receipt.identity.target)) {
      return const FuelDraftProjection._(FuelDraftProjectionStatus.unavailableObservation);
    }
    final settled = Completer<void>();
    _pending = settled;
    final partition = receipt.identity.target.partition;
    try {
      final (original, latest, evaluatedAt) = _ages(ticket, receipt);
      if (original == FuelObservationFreshness.unknown || latest == FuelObservationFreshness.unknown) {
        return const FuelDraftProjection._(FuelDraftProjectionStatus.unknownFreshness);
      }
      if (original != FuelObservationFreshness.freshCandidate ||
          latest != FuelObservationFreshness.freshCandidate) {
        return const FuelDraftProjection._(FuelDraftProjectionStatus.stale);
      }
      final view = FuelDraftView._(receipt._history, evaluatedAt);
      _guard(ticket, partition);
      return FuelDraftProjection._(FuelDraftProjectionStatus.observed, view);
    } on _Revoked {
      return const FuelDraftProjection._(FuelDraftProjectionStatus.denied);
    } on _ClockUncertain {
      _blockAdmission();
      return const FuelDraftProjection._(FuelDraftProjectionStatus.unknownFreshness);
    } on Object {
      if (!_current(ticket, partition)) {
        return const FuelDraftProjection._(FuelDraftProjectionStatus.denied);
      }
      _blockAdmission();
      rethrow;
    } finally {
      _pending = null;
      settled.complete();
    }
  }

  /// Compare a historical original with a fresh *locally observed* latest.
  /// The original need not be fresh: report its age status explicitly.
  /// Point collection coverage stays unverified on both observations.
  FuelReviewProjection reviewDraft(WorkspaceTicket ticket, FuelDraftReceipt receipt) {
    if (!isCurrentDraftReceipt(ticket, receipt)) {
      return const FuelReviewProjection._(FuelDraftProjectionStatus.denied);
    }
    if (_unconfirmedTargets.contains(receipt.identity.target)) {
      return const FuelReviewProjection._(FuelDraftProjectionStatus.unavailableObservation);
    }
    final settled = Completer<void>();
    _pending = settled;
    final partition = receipt.identity.target.partition;
    try {
      final (original, latest, evaluatedAt) = _ages(ticket, receipt);
      if (latest == FuelObservationFreshness.unknown) {
        return const FuelReviewProjection._(FuelDraftProjectionStatus.unknownFreshness);
      }
      if (latest != FuelObservationFreshness.freshCandidate) {
        return const FuelReviewProjection._(FuelDraftProjectionStatus.stale);
      }
      final evidence = FuelDraftReviewEvidence.compare(receipt._history, receipt._latest,
        originalFreshness: original);
      _guard(ticket, partition);
      return FuelReviewProjection._(FuelDraftProjectionStatus.observed, evidence, evaluatedAt);
    } on _Revoked {
      return const FuelReviewProjection._(FuelDraftProjectionStatus.denied);
    } on _ClockUncertain {
      _blockAdmission();
      return const FuelReviewProjection._(FuelDraftProjectionStatus.unknownFreshness);
    } on Object {
      if (!_current(ticket, partition)) {
        return const FuelReviewProjection._(FuelDraftProjectionStatus.denied);
      }
      _blockAdmission();
      rethrow;
    } finally {
      _pending = null;
      settled.complete();
    }
  }

  bool _freshOriginal(WorkspaceTicket ticket, FuelCandidateSnapshot snapshot) {
    final now = _observe(ticket, snapshot.identity.target.partition);
    if (now.isBefore(snapshot.manifest.observedThrough)) {
      _clockUncertain = true;
      throw const _ClockUncertain();
    }
    return FuelObservationFreshnessPolicy.evaluate(snapshot.manifest,
      now: now, maximumAge: _fixtureMaximumAge) == FuelObservationFreshness.freshCandidate;
  }

  @override
  Future<Result<FuelDraftCommitOutcome>> createDraft(
    WorkspaceTicket ticket, FuelDraftCreationRequest request,
    {required FuelSnapshotReadToken? receipt}
  ) async {
    final target = request.original.target;
    if (!_current(ticket, target.partition)) return const Result.ok(FuelDraftCommitOutcome.denied);
    if (_pending != null) return const Result.ok(FuelDraftCommitOutcome.busy);
    final pinned = _receipt;
    if (pinned == null || !identical(receipt, pinned) || pinned.identity != request.original ||
        _unconfirmedTargets.contains(target)) {
      return const Result.ok(FuelDraftCommitOutcome.invalidIntent);
    }
    return _commitDraft(ticket, target, (guard) async {
      final latest = await _readPinned(target, guard);
      guard();
      // The exact live receipt was already checked under the exclusive
      // owner. A changed persisted pointer now contradicts that receipt.
      if (latest == null || latest.identity != request.original) {
        FuelFixtureStorage.invalid();
      }
      FuelFixtureStorage.requireEquivalent(pinned._snapshot, latest);
      final prior = await FuelDraftFixtureStorage.readCurrent(_db, target, guard);
      guard();
      if (prior != null) return FuelDraftCommitOutcome.alreadyExists;
      if (!latest.master.active || !latest.vehicle.active) {
        return FuelDraftCommitOutcome.invalidIntent;
      }
      final history = FuelDraftHistory.start(identity: request.initial.draft,
        original: latest, initial: request.initial);
      await FuelDraftFixtureStorage.insertRoot(_db, history, guard);
      await _publishRevision(history, null, guard);
      return FuelDraftCommitOutcome.committedCurrent;
    }, preflight: () => _freshOriginal(ticket, pinned._snapshot));
  }

  @override
  Future<Result<FuelDraftCommitOutcome>> changeDraft(
    WorkspaceTicket ticket, FuelRevisionStep step,
    {required FuelDraftReadToken? receipt}
  ) async {
    final target = step.expected.draft.target;
    if (!_current(ticket, target.partition)) return const Result.ok(FuelDraftCommitOutcome.denied);
    if (_pending != null) return const Result.ok(FuelDraftCommitOutcome.busy);
    final pinned = _draftReceipt;
    if (pinned == null || !identical(receipt, pinned) || pinned.revision != step.expected) {
      return const Result.ok(FuelDraftCommitOutcome.staleRevision);
    }
    return _commitDraft(ticket, target, (guard) async {
      final latest = await _readPinned(target, guard);
      if (latest == null) FuelFixtureStorage.invalid();
      final prior = await FuelDraftFixtureStorage.readCurrent(_db, target, guard);
      guard();
      // A stale caller was rejected before admission. A discrepancy here
      // is an integrity fault, not an ordinary optimistic-CAS miss.
      if (prior == null || prior.current.identity != step.expected) {
        FuelFixtureStorage.invalid();
      }
      FuelFixtureStorage.requireEquivalent(pinned._latest, latest);
      FuelDraftFixtureStorage.requireEquivalent(pinned._history, prior);
      final FuelDraftHistory next;
      try {
        next = prior.apply(step);
      } on ArgumentError {
        return FuelDraftCommitOutcome.invalidIntent;
      }
      await _publishRevision(next, prior.current.identity, guard);
      return FuelDraftCommitOutcome.committedCurrent;
    }, preflight: () {
      // A retained original may be old; local edits never imply current
      // server eligibility. Still reject an uncertain owner clock.
      _ages(ticket, pinned);
      return true;
    });
  }

  Future<void> _publishRevision(FuelDraftHistory next,
    FuelRevisionIdentity? previous, void Function() guard,
  ) async {
    await FuelDraftFixtureStorage.insertRevision(_db, next, guard);
    final readback = await FuelDraftFixtureStorage.reconstruct(_db, next.identity.target, guard);
    FuelDraftFixtureStorage.requireEquivalent(next, readback);
    guard();
    await _beforePointer?.call();
    guard();
    await FuelDraftFixtureStorage.switchPointer(_db, next, previous, guard);
    guard();
  }

  Future<Result<FuelDraftCommitOutcome>> _commitDraft(
    WorkspaceTicket ticket, FuelCandidateTarget target,
    Future<FuelDraftCommitOutcome> Function(void Function()) work,
    {bool Function()? preflight},
  ) async {
    final partition = target.partition;
    _invalidateReceipts();
    final settled = Completer<void>();
    _pending = settled;
    var transactionStarted = false;
    void guard() => _guard(ticket, partition);
    try {
      guard();
      if (preflight != null && !preflight()) {
        return const Result.ok(FuelDraftCommitOutcome.invalidIntent);
      }
      guard();
      transactionStarted = true;
      final outcome = await _db.transaction(() async {
        guard();
        await FuelFixtureStorage.requireBinding(_db, partition, guard);
        final value = await work(guard);
        guard();
        return value;
      });
      if (outcome != FuelDraftCommitOutcome.committedCurrent) {
        return Result.ok(_current(ticket, partition) ? outcome : FuelDraftCommitOutcome.denied);
      }
      await _afterCommit?.call();
      return Result.ok(_current(ticket, partition) ? FuelDraftCommitOutcome.committedCurrent
          : FuelDraftCommitOutcome.committedHidden);
    } on _ClockUncertain {
      if (transactionStarted) {
        _reviewRequired = true;
        revoke();
        return const Result.ok(FuelDraftCommitOutcome.requiresReview);
      }
      if (!_current(ticket, partition)) return const Result.ok(FuelDraftCommitOutcome.denied);
      _blockAdmission();
      return const Result.error(SecurityFailure());
    } on Object {
      if (!transactionStarted) {
        if (!_current(ticket, partition)) return const Result.ok(FuelDraftCommitOutcome.denied);
        _blockAdmission();
        rethrow;
      }
      _reviewRequired = true;
      revoke();
      return const Result.ok(FuelDraftCommitOutcome.requiresReview);
    } finally {
      _pending = null;
      settled.complete();
    }
  }

  Future<FuelFixtureCloseOutcome> drainAndClose() {
    final existing = _close;
    if (existing != null) return existing;
    _closing = true;
    revoke();
    final pending = _pending?.future;
    final completion = Completer<FuelFixtureCloseOutcome>();
    _close = completion.future;
    unawaited(_finishClose(pending, completion));
    return completion.future;
  }

  Future<void> _finishClose(Future<void>? pending,
    Completer<FuelFixtureCloseOutcome> completion,
  ) async {
    try {
      await pending;
      await _db.close();
      completion.complete(_reviewRequired ? FuelFixtureCloseOutcome.closedRequiresReview
          : FuelFixtureCloseOutcome.closed);
    } on Object {
      _reviewRequired = true;
      completion.complete(FuelFixtureCloseOutcome.closeUnconfirmed);
    }
  }

  /// Metadata-only fixture diagnostic, never a repair or authorization path.
  Future<FuelSnapshotAudit> auditForTest(FuelCandidateTarget target) async {
    if (_closing || _pending != null ||
        target.partition.binding != FuelCandidateDatabase.fixtureBinding) {
      throw StateError('Fuel fixture diagnostic unavailable.');
    }
    final settled = Completer<void>();
    _pending = settled;
    final key = FuelFixtureStorage.targetKey(target);
    const predicate = FuelFixtureStorage.targetPredicate;
    void guard() {}
    try {
      return await _db.transaction(() async => FuelSnapshotAudit(
        activeGeneration: await FuelFixtureStorage.pointer(_db, target, guard),
        generationCount: await FuelFixtureStorage.count(_db, 'fuel_snapshots', predicate, key, guard),
        pointCount: await FuelFixtureStorage.count(_db, 'fuel_snapshot_points', predicate, key, guard),
        groupCount: await FuelFixtureStorage.count(_db, 'fuel_snapshot_groups', predicate, key, guard),
      ));
    } finally {
      _pending = null;
      settled.complete();
    }
  }
}
