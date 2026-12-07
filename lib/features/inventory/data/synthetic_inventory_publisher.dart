import 'dart:async';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import '../domain/inventory_candidate_generation.dart';
import '../domain/inventory_candidate_ports.dart';
import '../domain/inventory_stage_pages.dart';
import '../domain/synthetic_inventory_staged_refresh.dart';
import 'inventory_candidate_database.dart';
import 'inventory_fixture_codec.dart';
import 'inventory_fixture_storage.dart';

enum InventoryFixtureCloseOutcome { closed, closedRequiresReview, closeUnconfirmed }

/// Test-only metadata, not a read receipt or entitlement.
final class InventoryPublicationAudit {
  const InventoryPublicationAudit({
    required this.activeGeneration, required this.generationCount,
    required this.recordCount, required this.evidenceCount,
  });
  final String? activeGeneration;
  final int generationCount, recordCount, evidenceCount;
  @override
  String toString() => 'InventoryPublicationAudit(redacted)';
}

final class _Revoked implements Exception {
  const _Revoked();
}

final class _ClockUncertain implements Exception {
  const _ClockUncertain();
}

/// Single in-process owner of a private fabricated memory database.
/// Sources/clock are synthetic; no arbitrary generation or executor input.
/// Test barriers must settle, never await this owner's drain, and never
/// perform database side effects. No operational entitlement or recovery.
final class SyntheticInventoryPublisher implements SyntheticInventoryPublicationOwner {
  SyntheticInventoryPublisher({
    required SyntheticInventoryPageSource source,
    required DateTime Function() clock,
    Future<void> Function()? beforePointerForTest,
    Future<void> Function()? afterCommitForTest,
  }) : _source = source, _clock = clock,
       _beforePointer = beforePointerForTest, _afterCommit = afterCommitForTest,
       _db = InventoryCandidateDatabase.syntheticMemory();

  final SyntheticInventoryPageSource _source;
  final DateTime Function() _clock;
  final Future<void> Function()? _beforePointer, _afterCommit;
  final InventoryCandidateDatabase _db;
  final _admission = WorkspaceAdmission();
  InventoryCandidatePartition? _partition;
  SyntheticInventoryStagedRefresh? _refresh;
  Completer<void>? _pending;
  Future<InventoryFixtureCloseOutcome>? _close;
  DateTime? _highWater;
  bool _clockUncertain = false;
  bool _admissionFaulted = false;
  bool _reviewRequired = false;
  bool _closing = false;

  bool get reviewRequired => _reviewRequired;
  bool get admissionFaulted => _admissionFaulted;

  WorkspaceTicket? activate(InventoryCandidatePartition partition) {
    if (_pending != null || _closing || _reviewRequired || _admissionFaulted ||
        partition.binding != InventoryCandidateDatabase.fixtureBinding) return null;
    _partition = partition;
    return _admission.activate(partition.workspace);
  }

  bool _current(WorkspaceTicket ticket, InventoryCandidatePartition partition) =>
      !_closing && !_reviewRequired && !_admissionFaulted &&
      _partition == partition && _admission.accepts(ticket, partition.workspace);

  void _guard(WorkspaceTicket ticket, InventoryCandidatePartition partition) {
    if (!_current(ticket, partition)) throw const _Revoked();
  }

  void revoke() {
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

  // Shared across both inventory kinds and every stage of this owner.
  // Not trusted or durable wall/elapsed time.
  DateTime _observe(WorkspaceTicket ticket, InventoryCandidatePartition partition) {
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
  Future<Result<InventoryPublicationOutcome>> refreshAndPublish(
    WorkspaceTicket ticket, InventoryPublicationRequest request,
  ) async {
    final next = request.next;
    final partition = next.partition;
    if (!_current(ticket, partition)) {
      return const Result.ok(InventoryPublicationOutcome.denied);
    }
    if (_pending != null) return const Result.ok(InventoryPublicationOutcome.busy);
    final settled = Completer<void>();
    _pending = settled;
    var transactionStarted = false;
    void guard() => _guard(ticket, partition);
    try {
      final refresh = SyntheticInventoryStagedRefresh(partition: partition,
        admission: _admission, ticket: ticket, source: _source,
        clock: () => _observe(ticket, partition));
      _refresh = refresh;
      final staged = await refresh.stage(next);
      _refresh = null;
      if (!_current(ticket, partition)) return const Result.ok(InventoryPublicationOutcome.denied);
      if (staged is Err<InventoryCandidateGeneration>) {
        final failure = staged.failure;
        if (_blocksAdmission(failure)) _blockAdmission();
        return Result.error(failure);
      }
      final generation = (staged as Ok<InventoryCandidateGeneration>).value;
      if (generation.identity != next) {
        _blockAdmission();
        return const Result.error(InvalidResponseFailure());
      }
      transactionStarted = true;
      final outcome = await _db.transaction(() async {
        guard();
        await InventoryFixtureStorage.requireBinding(_db, partition, guard);
        final previous = await InventoryFixtureStorage.pointer(_db, partition, next.kind, guard);
        if (previous == null) {
          await InventoryFixtureStorage.requireAbsent(_db, partition, next.kind, guard);
        } else {
          await InventoryFixtureStorage.reconstruct(_db,
            InventoryGenerationIdentity(partition: partition, kind: next.kind, generationId: previous), guard);
        }
        guard();
        if (previous != request.expectedPrevious?.generationId ||
            await InventoryFixtureStorage.exists(_db, next, guard)) {
          guard();
          return InventoryPublicationOutcome.previousMismatch;
        }
        guard();
        await InventoryFixtureStorage.insertGeneration(_db, generation, guard);
        final reconstructed = await InventoryFixtureStorage.reconstruct(_db, next, guard);
        InventoryFixtureCodec.requireEquivalent(generation, reconstructed);
        guard();
        await _beforePointer?.call();
        guard();
        await InventoryFixtureStorage.switchPointer(_db, next, previous, guard);
        guard();
        return InventoryPublicationOutcome.committedCurrent;
      });
      if (outcome == InventoryPublicationOutcome.previousMismatch) {
        return Result.ok(_current(ticket, partition) ? outcome : InventoryPublicationOutcome.denied);
      }
      await _afterCommit?.call();
      return Result.ok(_current(ticket, partition) ? InventoryPublicationOutcome.committedCurrent
          : InventoryPublicationOutcome.committedHidden);
    } on _ClockUncertain {
      if (!_current(ticket, partition)) return const Result.ok(InventoryPublicationOutcome.denied);
      _blockAdmission();
      return const Result.error(SecurityFailure());
    } on Object {
      if (!transactionStarted) {
        if (!_current(ticket, partition)) return const Result.ok(InventoryPublicationOutcome.denied);
        _blockAdmission();
        rethrow;
      }
      // Even a deliberate precommit abort is not proof of rollback.
      _reviewRequired = true;
      revoke();
      return const Result.ok(InventoryPublicationOutcome.requiresReview);
    } finally {
      _refresh = null;
      _pending = null;
      settled.complete();
    }
  }

  /// Terminal fixture disposal, not persistent-store repair. A nonsettling
  /// source/barrier keeps the owner blocked; no forced close or retry.
  Future<InventoryFixtureCloseOutcome> drainAndClose() {
    final existing = _close;
    if (existing != null) return existing;
    _closing = true;
    revoke();
    final pending = _pending?.future;
    final completion = Completer<InventoryFixtureCloseOutcome>();
    _close = completion.future;
    unawaited(_finishClose(pending, completion));
    return completion.future;
  }

  Future<void> _finishClose(Future<void>? pending,
    Completer<InventoryFixtureCloseOutcome> completion,
  ) async {
    try {
      await pending;
      await _db.close();
      completion.complete(_reviewRequired ? InventoryFixtureCloseOutcome.closedRequiresReview
          : InventoryFixtureCloseOutcome.closed);
    } on Object {
      _reviewRequired = true;
      completion.complete(InventoryFixtureCloseOutcome.closeUnconfirmed);
    }
  }

  /// Serialized metadata diagnostic only; no access to payload/executor,
  /// no review reset. Explicitly usable after revocation for test evidence.
  Future<InventoryPublicationAudit> auditForTest(
    InventoryCandidatePartition partition, InventoryGenerationKind kind,
  ) async {
    if (_closing || _pending != null ||
        partition.binding != InventoryCandidateDatabase.fixtureBinding) {
      throw StateError('Inventory fixture diagnostic unavailable.');
    }
    final settled = Completer<void>();
    _pending = settled;
    void guard() {} // Deliberate fixture diagnostic, not session admission.
    try {
      return await _db.transaction(() async => InventoryPublicationAudit(
        activeGeneration: await InventoryFixtureStorage.pointer(_db, partition, kind, guard),
        generationCount: await InventoryFixtureStorage.generationCount(_db, partition, kind, guard),
        recordCount: await InventoryFixtureStorage.recordCount(_db, partition, kind, guard),
        evidenceCount: await InventoryFixtureStorage.evidenceCount(_db, partition, kind, guard),
      ));
    } finally {
      _pending = null;
      settled.complete();
    }
  }
}
