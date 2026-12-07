import 'dart:async';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import '../domain/inventory_assignment_evidence.dart';
import '../domain/inventory_candidate_generation.dart';
import '../domain/inventory_candidate_limits.dart';
import '../domain/inventory_candidate_ports.dart';
import '../domain/inventory_local_resolution.dart';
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

/// Latest-read metadata only. No public generation/payload accessor.
final class InventoryCacheReceipt {
  InventoryCacheReceipt._(this._generation);
  final InventoryCandidateGeneration _generation;
  InventoryGenerationIdentity get identity => _generation.identity;
  InventoryCoverage get coverage => _generation.coverage;
  DateTime get observedFrom => _generation.observedFrom;
  DateTime get observedThrough => _generation.observedThrough;
  bool get isEmpty => switch (_generation) {
    InventoryVehicleGeneration v => v.rows.isEmpty,
    InventoryGpsGeneration g => g.rows.isEmpty,
  };
  @override
  String toString() => 'InventoryCacheReceipt(redacted)';
}

enum InventoryLookupStatus {
  denied, unknownFreshness, stale, invalidInput, emptyCapture,
  ambiguousCapture, noObservedMatch, uniqueCandidate, ambiguousCandidates,
}

final class InventoryObservedMatch {
  const InventoryObservedMatch._(this.identity, this.recordId, this.active, this.identifier);
  final InventoryGenerationIdentity identity;
  final String recordId;
  final bool active;
  final String identifier;
  @override
  String toString() => 'InventoryObservedMatch(redacted)';
}

/// Only current lookup object from this owner can be selected; retaining
/// a previously exposed match cannot be retroactively undone.
final class InventoryLookupResult {
  InventoryLookupResult._(this.status, {this.identity, this.coverage,
    List<InventoryObservedMatch> matches = const []})
      : matches = List.unmodifiable(matches);
  final InventoryLookupStatus status;
  final InventoryGenerationIdentity? identity;
  final InventoryCoverage? coverage;
  final List<InventoryObservedMatch> matches;
  @override
  String toString() => 'InventoryLookupResult(redacted)';
}

enum InventorySelectionStatus { denied, unknownFreshness, stale, invalidSelection, selectedCandidate }

final class InventorySelection {
  const InventorySelection._(this.status, [this.match]);
  final InventorySelectionStatus status;
  final InventoryObservedMatch? match;
  @override
  String toString() => 'InventorySelection(redacted)';
}

/// Both exact pointers pinned in a single read transaction. Metadata only;
/// missing kind differs from an observed empty generation.
final class InventoryPairReceipt {
  InventoryPairReceipt._(this.partition, this._vehicles, this._gps);
  final InventoryCandidatePartition partition;
  final InventoryVehicleGeneration? _vehicles;
  final InventoryGpsGeneration? _gps;
  InventoryGenerationIdentity? get vehicleIdentity => _vehicles?.identity;
  InventoryGenerationIdentity? get gpsIdentity => _gps?.identity;
  InventoryObservationInterval? get vehicleInterval => _vehicles?.manifest.interval;
  InventoryObservationInterval? get gpsListInterval => _gps?.manifest.listInterval;
  InventoryObservationInterval? get gpsUnassignedInterval => _gps?.manifest.unassignedInterval;
  InventoryCoverage? get vehicleCoverage => _vehicles?.coverage;
  InventoryCoverage? get gpsCoverage => _gps?.coverage;
  bool? get vehicleEmpty => _vehicles?.rows.isEmpty;
  bool? get gpsEmpty => _gps?.rows.isEmpty;
  @override
  String toString() => 'InventoryPairReceipt(redacted)';
}

enum InventoryAssignmentProjectionStatus {
  denied, noCache, invalidInput, unknownFreshness, stale, observed,
}

final class InventoryAssignmentProjection {
  const InventoryAssignmentProjection._(this.status, [this.evidence]);
  final InventoryAssignmentProjectionStatus status;
  final InventoryAssignmentEvidence? evidence;
  @override
  String toString() => 'InventoryAssignmentProjection(redacted)';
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
    Future<void> Function()? beforeReadReturnForTest,
    Duration? vehicleFixtureMaximumAge,
    Duration? gpsFixtureMaximumAge,
  }) : _source = source, _clock = clock,
       _beforePointer = beforePointerForTest, _afterCommit = afterCommitForTest,
       _beforeReadReturn = beforeReadReturnForTest,
       _vehicleMaximumAge = vehicleFixtureMaximumAge, _gpsMaximumAge = gpsFixtureMaximumAge,
       _db = InventoryCandidateDatabase.syntheticMemory();

  final SyntheticInventoryPageSource _source;
  final DateTime Function() _clock;
  final Future<void> Function()? _beforePointer, _afterCommit, _beforeReadReturn;
  final Duration? _vehicleMaximumAge, _gpsMaximumAge;
  InventoryCacheReceipt? _receipt;
  InventoryPairReceipt? _pair;
  InventoryLookupResult? _lookup;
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
    _invalidateRead();
    _partition = partition;
    return _admission.activate(partition.workspace);
  }

  bool _current(WorkspaceTicket ticket, InventoryCandidatePartition partition) =>
      !_closing && !_reviewRequired && !_admissionFaulted &&
      _partition == partition && _admission.accepts(ticket, partition.workspace);

  void _guard(WorkspaceTicket ticket, InventoryCandidatePartition partition) {
    if (!_current(ticket, partition)) throw const _Revoked();
  }

  void _invalidateRead() {
    _receipt = null;
    _pair = null;
    _lookup = null;
  }

  void revoke() {
    _invalidateRead();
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
    _invalidateRead();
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

  /// Same private owner; confirmed absent pointer is Ok(null), not a
  /// denied/invalid/empty generation. Read transaction pins one exact kind.
  Future<Result<InventoryCacheReceipt?>> readActive(
    WorkspaceTicket ticket, InventoryCandidatePartition partition, InventoryGenerationKind kind,
  ) async {
    if (_reviewRequired) return const Result.error(StorageFailure());
    if (!_current(ticket, partition)) return const Result.error(AuthorizationFailure());
    if (_pending != null) return const Result.error(InvalidOperationFailure());
    _invalidateRead();
    final settled = Completer<void>();
    _pending = settled;
    void guard() => _guard(ticket, partition);
    try {
      final generation = await _db.transaction(() async {
        guard();
        await InventoryFixtureStorage.requireBinding(_db, partition, guard);
        return _readPinned(partition, kind, guard);
      });
      guard();
      await _beforeReadReturn?.call();
      guard();
      if (generation == null) return const Result.ok(null);
      final receipt = InventoryCacheReceipt._(generation);
      _receipt = receipt;
      return Result.ok(receipt);
    } on _Revoked {
      return const Result.error(CancelledFailure());
    } on Object {
      // Do not mask a storage/integrity fault with concurrent revocation.
      _reviewRequired = true;
      revoke();
      return const Result.error(StorageFailure());
    } finally {
      _pending = null;
      settled.complete();
    }
  }

  Future<InventoryCandidateGeneration?> _readPinned(
    InventoryCandidatePartition partition, InventoryGenerationKind kind, void Function() guard,
  ) async {
    final pointer = await InventoryFixtureStorage.pointer(_db, partition, kind, guard);
    if (pointer == null) {
      await InventoryFixtureStorage.requireAbsent(_db, partition, kind, guard);
      guard();
      return null;
    }
    final value = await InventoryFixtureStorage.reconstruct(_db,
      InventoryGenerationIdentity(partition: partition, kind: kind, generationId: pointer), guard);
    guard();
    return value;
  }

  /// One serialized transaction, never a join of two caller-held receipts.
  Future<Result<InventoryPairReceipt>> readPair(
    WorkspaceTicket ticket, InventoryCandidatePartition partition,
  ) async {
    if (_reviewRequired) return const Result.error(StorageFailure());
    if (!_current(ticket, partition)) return const Result.error(AuthorizationFailure());
    if (_pending != null) return const Result.error(InvalidOperationFailure());
    _invalidateRead();
    final settled = Completer<void>();
    _pending = settled;
    void guard() => _guard(ticket, partition);
    try {
      final pair = await _db.transaction(() async {
        guard();
        await InventoryFixtureStorage.requireBinding(_db, partition, guard);
        final vehicles = await _readPinned(partition, InventoryGenerationKind.vehicle, guard);
        guard();
        final gps = await _readPinned(partition, InventoryGenerationKind.gps, guard);
        guard();
        return InventoryPairReceipt._(partition,
          vehicles as InventoryVehicleGeneration?, gps as InventoryGpsGeneration?);
      });
      guard();
      await _beforeReadReturn?.call();
      guard();
      _pair = pair;
      return Result.ok(pair);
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

  /// Classify one exact device ID using only current pinned evidence.
  /// Both generations must exist and be fresh on the same clock sample.
  InventoryAssignmentProjection observeAssignment(
    WorkspaceTicket ticket, InventoryPairReceipt pair, String deviceId,
  ) {
    if (_pending != null || !identical(pair, _pair) ||
        !_current(ticket, pair.partition)) {
      return const InventoryAssignmentProjection._(InventoryAssignmentProjectionStatus.denied);
    }
    final vehicles = pair._vehicles;
    final gps = pair._gps;
    if (vehicles == null || gps == null) {
      return const InventoryAssignmentProjection._(InventoryAssignmentProjectionStatus.noCache);
    }
    final settled = Completer<void>();
    _pending = settled;
    try {
      try {
        InventoryCandidateLimits.id(deviceId);
      } on ArgumentError {
        return const InventoryAssignmentProjection._(InventoryAssignmentProjectionStatus.invalidInput);
      }
      final now = _observe(ticket, pair.partition);
      if (now.isBefore(vehicles.observedThrough) || now.isBefore(gps.observedThrough)) {
        _clockUncertain = true;
        throw const _ClockUncertain();
      }
      final v = InventoryFreshnessPolicy.evaluate(vehicles, now: now,
        fixtureMaximumAge: _vehicleMaximumAge);
      final g = InventoryFreshnessPolicy.evaluate(gps, now: now,
        fixtureMaximumAge: _gpsMaximumAge);
      if (v == InventoryFreshness.unknown || g == InventoryFreshness.unknown) {
        return const InventoryAssignmentProjection._(InventoryAssignmentProjectionStatus.unknownFreshness);
      }
      if (v != InventoryFreshness.freshCandidate || g != InventoryFreshness.freshCandidate) {
        return const InventoryAssignmentProjection._(InventoryAssignmentProjectionStatus.stale);
      }
      final evidence = InventoryAssignmentEvidence.derive(vehicles, gps, deviceId);
      _guard(ticket, pair.partition);
      return InventoryAssignmentProjection._(InventoryAssignmentProjectionStatus.observed, evidence);
    } on _Revoked {
      return const InventoryAssignmentProjection._(InventoryAssignmentProjectionStatus.denied);
    } on _ClockUncertain {
      return const InventoryAssignmentProjection._(InventoryAssignmentProjectionStatus.unknownFreshness);
    } on Object {
      if (!_current(ticket, pair.partition)) {
        return const InventoryAssignmentProjection._(InventoryAssignmentProjectionStatus.denied);
      }
      _blockAdmission();
      rethrow;
    } finally {
      _pending = null;
      settled.complete();
    }
  }

  InventoryFreshness _freshness(WorkspaceTicket ticket, InventoryCacheReceipt receipt) {
    final now = _observe(ticket, receipt.identity.partition);
    if (now.isBefore(receipt.observedThrough)) {
      _clockUncertain = true;
      throw const _ClockUncertain();
    }
    return InventoryFreshnessPolicy.evaluate(receipt._generation, now: now,
      fixtureMaximumAge: receipt.identity.kind == InventoryGenerationKind.vehicle
          ? _vehicleMaximumAge : _gpsMaximumAge);
  }

  bool _usable(WorkspaceTicket ticket, InventoryCacheReceipt receipt) =>
      identical(receipt, _receipt) && _current(ticket, receipt.identity.partition);

  /// Caller chooses a namespace. No route parsing, network lookup, fuzzy
  /// matching or device action. One latest receipt/result per owner.
  InventoryLookupResult lookup(
    WorkspaceTicket ticket, InventoryCacheReceipt receipt,
    InventoryIdentifierKind kind, Iterable<String?> captures,
  ) {
    if (_pending != null || !_usable(ticket, receipt)) {
      return InventoryLookupResult._(InventoryLookupStatus.denied);
    }
    _lookup = null;
    if (kind.inventoryKind != receipt.identity.kind) {
      return InventoryLookupResult._(InventoryLookupStatus.denied);
    }
    final settled = Completer<void>();
    _pending = settled; // Also guards reentrant clock/iterable callbacks.
    try {
      final capture = InventoryIdentifierPolicy.capture(kind, captures);
      _guard(ticket, receipt.identity.partition);
      final freshness = _freshness(ticket, receipt);
      if (freshness != InventoryFreshness.freshCandidate) {
        return InventoryLookupResult._(freshness == InventoryFreshness.stale
            ? InventoryLookupStatus.stale : InventoryLookupStatus.unknownFreshness);
      }
      if (capture.status != InventoryCaptureStatus.single) {
        return InventoryLookupResult._(switch (capture.status) {
          InventoryCaptureStatus.empty => InventoryLookupStatus.emptyCapture,
          InventoryCaptureStatus.invalid => InventoryLookupStatus.invalidInput,
          InventoryCaptureStatus.ambiguous => InventoryLookupStatus.ambiguousCapture,
          InventoryCaptureStatus.single => throw StateError('Invalid capture state.'),
        });
      }
      final matches = <InventoryObservedMatch>[];
      void add(String id, bool active, String? observed) {
        if (observed != null &&
            InventoryIdentifierPolicy.matches(kind, observed, capture.value!)) {
          matches.add(InventoryObservedMatch._(receipt.identity, id, active, observed));
        }
      }
      switch (receipt._generation) {
        case InventoryVehicleGeneration v:
          for (final row in v.rows) {
            add(row.id, row.active, kind == InventoryIdentifierKind.vehicleId ? row.id : row.plateNumber);
          }
        case InventoryGpsGeneration g:
          for (final row in g.rows) {
            add(row.id, row.active, kind == InventoryIdentifierKind.deviceId ? row.id : row.externalId);
          }
      }
      _guard(ticket, receipt.identity.partition);
      final result = InventoryLookupResult._(switch (matches.length) {
        0 => InventoryLookupStatus.noObservedMatch,
        1 => InventoryLookupStatus.uniqueCandidate,
        _ => InventoryLookupStatus.ambiguousCandidates,
      }, identity: receipt.identity, coverage: receipt.coverage, matches: matches);
      _lookup = result;
      return result;
    } on _Revoked {
      return InventoryLookupResult._(InventoryLookupStatus.denied);
    } on _ClockUncertain {
      return InventoryLookupResult._(InventoryLookupStatus.unknownFreshness);
    } on Object {
      if (!_current(ticket, receipt.identity.partition)) {
        return InventoryLookupResult._(InventoryLookupStatus.denied);
      }
      _blockAdmission();
      rethrow;
    } finally {
      _pending = null;
      settled.complete();
    }
  }

  /// Explicit exact record selection, including unique results. Recheck
  /// freshness and latest receipt/result. No implicit first match or grant.
  InventorySelection select(
    WorkspaceTicket ticket, InventoryLookupResult result, String recordId,
  ) {
    final receipt = _receipt;
    if (_pending != null || receipt == null || !_usable(ticket, receipt) ||
        !identical(result, _lookup)) {
      return const InventorySelection._(InventorySelectionStatus.denied);
    }
    _lookup = null; // Single-use selection; another selection needs lookup.
    final settled = Completer<void>();
    _pending = settled;
    try {
      final freshness = _freshness(ticket, receipt);
      if (freshness != InventoryFreshness.freshCandidate) {
        return InventorySelection._(freshness == InventoryFreshness.stale
            ? InventorySelectionStatus.stale : InventorySelectionStatus.unknownFreshness);
      }
      try {
        InventoryCandidateLimits.id(recordId);
      } on ArgumentError {
        return const InventorySelection._(InventorySelectionStatus.invalidSelection);
      }
      final matches = result.matches.where((m) => m.recordId == recordId);
      if (matches.length != 1) {
        return const InventorySelection._(InventorySelectionStatus.invalidSelection);
      }
      _guard(ticket, receipt.identity.partition);
      return InventorySelection._(InventorySelectionStatus.selectedCandidate, matches.single);
    } on _Revoked {
      return const InventorySelection._(InventorySelectionStatus.denied);
    } on _ClockUncertain {
      return const InventorySelection._(InventorySelectionStatus.unknownFreshness);
    } on Object {
      if (!_current(ticket, receipt.identity.partition)) {
        return const InventorySelection._(InventorySelectionStatus.denied);
      }
      _blockAdmission();
      rethrow;
    } finally {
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
