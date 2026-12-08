import 'dart:async';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import '../domain/fuel_candidate_ports.dart';
import '../domain/fuel_candidate_snapshot.dart';
import '../domain/fuel_stage_observations.dart';
import '../domain/synthetic_fuel_staged_refresh.dart';
import 'fuel_candidate_database.dart';
import 'fuel_fixture_storage.dart';

enum FuelFixtureCloseOutcome { closed, closedRequiresReview, closeUnconfirmed }

/// Only metadata leaves this owner at E. F must pin the original internally
/// and revalidate freshness and current admission before any draft creation.
final class FuelSnapshotReceipt {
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
final class SyntheticFuelPublisher implements SyntheticFuelSnapshotPublicationOwner {
  SyntheticFuelPublisher({
    required SyntheticFuelObservationSource source,
    required DateTime Function() clock,
    Future<void> Function()? beforePointerForTest,
    Future<void> Function()? afterCommitForTest,
    Future<void> Function()? beforeReadReturnForTest,
  }) : _source = source, _clock = clock,
       _beforePointer = beforePointerForTest, _afterCommit = afterCommitForTest,
       _beforeReadReturn = beforeReadReturnForTest,
       _db = FuelCandidateDatabase.syntheticMemory();

  final SyntheticFuelObservationSource _source;
  final DateTime Function() _clock;
  final Future<void> Function()? _beforePointer, _afterCommit, _beforeReadReturn;
  final FuelCandidateDatabase _db;
  final _admission = WorkspaceAdmission();
  FuelCandidatePartition? _partition;
  SyntheticFuelStagedRefresh? _refresh;
  FuelSnapshotReceipt? _receipt;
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
    _receipt = null;
    _partition = partition;
    return _admission.activate(partition.workspace);
  }

  bool _current(WorkspaceTicket ticket, FuelCandidatePartition partition) =>
      !_closing && !_reviewRequired && !_admissionFaulted &&
      _partition == partition && _admission.accepts(ticket, partition.workspace);

  void _guard(WorkspaceTicket ticket, FuelCandidatePartition partition) {
    if (!_current(ticket, partition)) throw const _Revoked();
  }

  void revoke() {
    _receipt = null;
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
    _receipt = null;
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
    _receipt = null;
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
