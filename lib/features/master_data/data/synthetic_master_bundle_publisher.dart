import 'dart:async';

import 'package:drift/drift.dart';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import '../domain/master_bundle.dart';
import '../domain/master_bundle_ports.dart';
import '../domain/master_bundle_rows.dart';
import '../domain/master_freshness.dart';
import '../domain/synthetic_master_staged_refresh.dart';
import 'master_bundle_database.dart';
import 'master_bundle_record_decoder.dart';
import 'master_fixture_integrity.dart';

/// Metadata-only diagnostic for fabricated fixture tests. Not a read model,
/// authority, reconciliation result or permission to show cached payload.
final class MasterPublicationAudit {
  MasterPublicationAudit({
    required this.activeGeneration,
    required this.generationCount,
    required this.manifestCount,
    required Map<MasterDatasetKind, int> recordCounts,
  }) : recordCounts = Map.unmodifiable(recordCounts);

  final String? activeGeneration;
  final int generationCount;
  final int manifestCount;
  final Map<MasterDatasetKind, int> recordCounts;

  @override
  String toString() => 'MasterPublicationAudit(redacted)';
}

/// Owner-bound, one-read receipt; no public payload getter or constructor.
final class MasterCacheReceipt {
  MasterCacheReceipt._(this._bundle);
  final MasterBundle _bundle;
  MasterBundleIdentity get identity => _bundle.identity;
  DateTime get observedFrom => _bundle.observedFrom;
  DateTime get observedThrough => _bundle.observedThrough;
  bool get isEmpty => _bundle.datasets.values.every((d) => d.rows.isEmpty);
  MasterCoverage get coverage => MasterCoverage.completeObserved;
  @override
  String toString() => 'MasterCacheReceipt(redacted)';
}

enum MasterProjectionStatus { denied, unknownFreshness, stale, freshCandidate }

/// Synthetic cooperative projection only. A retained bundle cannot be
/// retroactively erased; recheck before every later presentation.
final class MasterCacheProjection {
  const MasterCacheProjection._(this.status, [this.bundle]);
  final MasterProjectionStatus status;
  final MasterBundle? bundle;
  @override
  String toString() => 'MasterCacheProjection(redacted)';
}

enum MasterFixtureCloseOutcome { closed, closedRequiresReview, closeUnconfirmed }

final class _ClockUncertain implements Exception {
  const _ClockUncertain();
}

final class _Revoked implements Exception {
  const _Revoked();
}

/// Single owner of a private, ephemeral fabricated master fixture database.
/// Never accepts a database/executor or a caller-provided staged bundle.
/// No operational admission, API, filesystem or storage registration.
/// Test hooks are barriers only, must settle and never await this owner's
/// own drain or invoke DB side effects. No durable reconciliation.
final class SyntheticMasterBundlePublisher {
  SyntheticMasterBundlePublisher({
    Future<void> Function()? beforePointerForTest,
    Future<void> Function()? afterCommitForTest,
    Future<void> Function()? beforeReadReturnForTest,
    Duration? fixtureMaximumAge,
  }) : _beforePointer = beforePointerForTest,
       _afterCommit = afterCommitForTest,
       _beforeReadReturn = beforeReadReturnForTest,
       _fixtureMaximumAge = fixtureMaximumAge,
       _db = MasterBundleDatabase.syntheticMemory();

  final MasterBundleDatabase _db;
  final Future<void> Function()? _beforePointer;
  final Future<void> Function()? _afterCommit;
  final Future<void> Function()? _beforeReadReturn;
  final Duration? _fixtureMaximumAge;
  MasterCacheReceipt? _receipt;
  DateTime? _clockHighWater;
  bool _clockUncertain = false;
  bool _admissionFaulted = false;
  final _admission = WorkspaceAdmission();
  Completer<void>? _pending;
  SyntheticMasterStagedRefresh? _refresh;
  MasterBundlePartition? _partition;
  bool _reviewRequired = false;
  bool _closing = false;
  Future<MasterFixtureCloseOutcome>? _close;

  bool get reviewRequired => _reviewRequired;
  bool get admissionFaulted => _admissionFaulted;

  WorkspaceTicket? activate(MasterBundlePartition partition) {
    if (_pending != null || _closing || _reviewRequired || _admissionFaulted ||
        partition.binding != MasterBundleDatabase.fixtureBinding) {
      return null;
    }
    _receipt = null;
    _partition = partition;
    return _admission.activate(partition.workspace);
  }

  bool _current(WorkspaceTicket ticket, MasterBundlePartition partition) =>
      !_closing && !_reviewRequired && !_admissionFaulted && _partition == partition &&
      _admission.accepts(ticket, partition.workspace);

  /// Hide synchronously, then signal cooperative stage cancellation.
  void revoke() {
    _receipt = null;
    _admission.invalidate();
    _partition = null;
    _refresh?.revoke();
  }

  /// Wait for all admitted work to actually settle. Explicit terminal
  /// disposal of this memory fixture, not recovery or destructive repair of
  /// an operational database. No new activation after close begins.
  Future<MasterFixtureCloseOutcome> drainAndClose() {
    final existing = _close;
    if (existing != null) return existing;
    _closing = true;
    revoke();
    final pending = _pending?.future;
    final completion = Completer<MasterFixtureCloseOutcome>();
    _close = completion.future;
    unawaited(_finishClose(pending, completion));
    return completion.future;
  }

  Future<void> _finishClose(
    Future<void>? pending,
    Completer<MasterFixtureCloseOutcome> completion,
  ) async {
    try {
      await pending;
      await _db.close();
      completion.complete(_reviewRequired
          ? MasterFixtureCloseOutcome.closedRequiresReview
          : MasterFixtureCloseOutcome.closed);
    } on Object {
      _reviewRequired = true;
      completion.complete(MasterFixtureCloseOutcome.closeUnconfirmed);
    }
  }

  /// Source and clock are fabricated fixtures. Capture expectedPrevious
  /// before starting; a stage result never escapes this owner. A fresh
  /// generation is mandatory even if all observed records are unchanged.
  Future<Result<MasterBundlePublicationOutcome>> refreshAndPublish(
    WorkspaceTicket ticket,
    MasterBundleIdentity identity, {
    required MasterBundleIdentity? expectedPrevious,
    required SyntheticMasterPageSource source,
    required DateTime Function() clock,
  }) async {
    if (!_current(ticket, identity.partition) ||
        (expectedPrevious != null &&
         expectedPrevious.partition != identity.partition)) {
      return const Result.ok(MasterBundlePublicationOutcome.denied);
    }
    if (_pending != null) {
      return const Result.ok(MasterBundlePublicationOutcome.busy);
    }
    if (expectedPrevious == identity) {
      return const Result.ok(MasterBundlePublicationOutcome.previousMismatch);
    }
    _receipt = null;
    final settled = Completer<void>();
    _pending = settled;
    var transactionStarted = false;
    try {
      final refresh = SyntheticMasterStagedRefresh(
        partition: identity.partition, admission: _admission,
        ticket: ticket, source: source, clock: () {
          _requireCurrent(ticket, identity.partition);
          final now = clock();
          _requireCurrent(ticket, identity.partition);
          if (!_observeClock(now)) throw const _ClockUncertain();
          return now;
        },
      );
      _refresh = refresh;
      final staged = await refresh.stage(identity);
      _refresh = null;
      if (!_current(ticket, identity.partition)) {
        return const Result.ok(MasterBundlePublicationOutcome.denied);
      }
      if (staged is Err<MasterBundle>) {
        final failure = staged.failure;
        if (_blocksFixtureAdmission(failure)) _blockAdmission();
        return Result.error(failure);
      }
      final bundle = (staged as Ok<MasterBundle>).value;
      if (bundle.identity != identity) {
        return const Result.error(InvalidResponseFailure());
      }
      transactionStarted = true;
      final outcome = await _db.transaction(() async {
        _requireCurrent(ticket, identity.partition);
        await MasterFixtureIntegrity.requireBinding(_db, identity.partition);
        _requireCurrent(ticket, identity.partition);
        final previous = await _pointer(identity.partition);
        _requireCurrent(ticket, identity.partition);
        if (previous == null) {
          await MasterFixtureIntegrity.requireAbsent(_db, identity.partition);
          _requireCurrent(ticket, identity.partition);
        }
        if (previous != expectedPrevious?.generationId ||
            await _generationExists(identity)) {
          _requireCurrent(ticket, identity.partition);
          return MasterBundlePublicationOutcome.previousMismatch;
        }
        _requireCurrent(ticket, identity.partition);
        final key = _scopeKey(identity.partition);
        final gen = [...key, identity.generationId];
        await _db.customStatement(
          'INSERT INTO master_workspace_partitions VALUES (?, ?, ?, ?) '
          'ON CONFLICT (store_id, organization_id, group_id, entitlement_epoch) DO NOTHING',
          key,
        );
        _requireCurrent(ticket, identity.partition);
        await _db.customStatement(
          'INSERT INTO master_bundle_generations VALUES (?, ?, ?, ?, ?)', gen,
        );
        _requireCurrent(ticket, identity.partition);
        for (final kind in MasterDatasetKind.values) {
          final observation = bundle.datasets[kind]!;
          final m = observation.manifest;
          await _db.customStatement(
            'INSERT INTO master_dataset_manifests VALUES '
            '(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [...gen, kind.name, m.coverage.name, m.expectedTotal,
              m.recordCount, m.pageCount, m.requestedPageSize,
              m.effectivePageSize, m.evidence.name,
              m.observedFrom.microsecondsSinceEpoch,
              m.observedThrough.microsecondsSinceEpoch],
          );
          _requireCurrent(ticket, identity.partition);
          for (final row in observation.rows) {
            await _insertRow(gen, row);
            _requireCurrent(ticket, identity.partition);
          }
        }
        await _verifyCounts(ticket, bundle);
        await _beforePointer?.call();
        _requireCurrent(ticket, identity.partition);
        if (expectedPrevious == null) {
          await _db.customStatement(
            'INSERT INTO active_master_bundles VALUES (?, ?, ?, ?, ?)', gen,
          );
        } else {
          await _db.customStatement(
            'UPDATE active_master_bundles SET generation_id = ? '
            'WHERE $_scopePredicate AND generation_id = ?',
            [identity.generationId, ...key, expectedPrevious.generationId],
          );
        }
        _requireCurrent(ticket, identity.partition);
        if (await _pointer(identity.partition) != identity.generationId) {
          throw StateError('Master fixture pointer mismatch.');
        }
        _requireCurrent(ticket, identity.partition);
        return MasterBundlePublicationOutcome.committedCurrent;
      });
      // Only a successfully returned transaction Future confirms commit.
      // A no-write CAS mismatch also requires successful settlement.
      if (outcome == MasterBundlePublicationOutcome.previousMismatch) {
        return Result.ok(_current(ticket, identity.partition)
            ? outcome : MasterBundlePublicationOutcome.denied);
      }
      await _afterCommit?.call();
      return Result.ok(_current(ticket, identity.partition)
          ? MasterBundlePublicationOutcome.committedCurrent
          : MasterBundlePublicationOutcome.committedHidden);
    } on _ClockUncertain {
      if (!_current(ticket, identity.partition)) {
        return const Result.ok(MasterBundlePublicationOutcome.denied);
      }
      _blockAdmission();
      return const Result.error(SecurityFailure());
    } on Object {
      if (!transactionStarted) {
        if (!_current(ticket, identity.partition)) {
          return const Result.ok(MasterBundlePublicationOutcome.denied);
        }
        rethrow;
      }
      // Do not infer rollback from an exception, even for a deliberate
      // precommit abort. Sticky review until explicit fixture disposal.
      _reviewRequired = true;
      revoke();
      return const Result.ok(MasterBundlePublicationOutcome.requiresReview);
    } finally {
      _refresh = null;
      _pending = null;
      settled.complete();
    }
  }

  // Conservative single-fixture policy: a current identity/security or
  // invalid-response fault permanently blocks this owner. Network failures
  // remain typed staging errors, not a real offline authorization.
  static bool _blocksFixtureAdmission(Failure failure) =>
      failure is AuthenticationFailure || failure is AuthorizationFailure ||
      failure is InactiveAccountFailure || failure is SecurityFailure ||
      failure is InvalidResponseFailure || failure is StorageFailure ||
      failure is AuthServiceFailure ||
      (failure is ClientFailure &&
          (failure.statusCode == 401 || failure.statusCode == 403));

  void _blockAdmission() {
    _admissionFaulted = true;
    revoke();
  }

  bool _observeClock(DateTime? now) {
    if (now == null || !now.isUtc ||
        (_clockHighWater != null && now.isBefore(_clockHighWater!))) {
      _clockUncertain = true;
    }
    if (_clockUncertain) return false;
    _clockHighWater = now;
    return true;
  }

  void _requireCurrent(WorkspaceTicket ticket, MasterBundlePartition partition) {
    if (!_current(ticket, partition)) throw const _Revoked();
  }

  static const _scopePredicate = 'store_id = ? AND organization_id = ? '
      'AND group_id = ? AND entitlement_epoch = ?';
  static const _generationPredicate = '$_scopePredicate AND generation_id = ?';

  static List<String> _scopeKey(MasterBundlePartition partition) => [
    partition.binding.storeId.value, partition.workspace.organizationId,
    partition.workspace.groupId, partition.workspace.epoch,
  ];

  Future<String?> _pointer(MasterBundlePartition partition) async {
    final row = await _db.customSelect(
      'SELECT generation_id FROM active_master_bundles WHERE $_scopePredicate',
      variables: _scopeKey(partition).map(Variable<String>.new).toList(),
    ).getSingleOrNull();
    if (row == null) return null;
    final value = row.data['generation_id'];
    if (value is! String) throw StateError('Invalid master fixture pointer.');
    return MasterBundleLimits.identifier(value);
  }

  Future<bool> _generationExists(MasterBundleIdentity identity) async =>
      await _count('master_bundle_generations', _generationPredicate,
        [..._scopeKey(identity.partition), identity.generationId]) != 0;

  Future<int> _count(String table, String predicate, List<String> key) async {
    // Identifiers and predicates are private constants, never caller input.
    final row = await _db.customSelect(
      'SELECT COUNT(*) AS n FROM $table WHERE $predicate',
      variables: key.map(Variable<String>.new).toList(),
    ).getSingle();
    return row.read<int>('n');
  }

  static String _payloadTable(MasterDatasetKind kind) => switch (kind) {
    MasterDatasetKind.organizations => 'master_organization_records',
    MasterDatasetKind.vehicleModels => 'master_vehicle_model_records',
    MasterDatasetKind.vehicleTypes => 'master_vehicle_type_records',
    MasterDatasetKind.dataSources => 'master_data_source_records',
  };

  Future<void> _insertRow(List<String> gen, MasterBundleRow row) {
    final common = [...gen, row.kind.name, row.id];
    final fields = switch (row) {
      MasterOrganizationRow r => <Object?>[r.name, r.code, r.active ? 1 : 0],
      MasterVehicleModelRow r => <Object?>[
        r.brand, r.model, r.active ? 1 : 0, r.tankCapacityL,
        r.defaultLowPercent, r.defaultReserveL, r.createdAt?.microsecondsSinceEpoch,
      ],
      MasterVehicleTypeRow r => <Object?>[
        r.code, r.name, r.active ? 1 : 0, r.marker,
        r.createdAt?.microsecondsSinceEpoch,
      ],
      MasterDataSourceRow r => <Object?>[
        r.name, r.code, r.type, r.createdAt?.microsecondsSinceEpoch,
      ],
    };
    final values = <Object?>[...common, ...fields];
    final placeholders = List.filled(values.length, '?').join(', ');
    return _db.customStatement(
      'INSERT INTO ${_payloadTable(row.kind)} VALUES ($placeholders)', values,
    );
  }

  Future<void> _verifyCounts(WorkspaceTicket ticket, MasterBundle bundle) async {
    final id = bundle.identity;
    final gen = [..._scopeKey(id.partition), id.generationId];
    if (await _count('master_dataset_manifests', _generationPredicate, gen) != 4) {
      throw StateError('Incomplete master fixture manifests.');
    }
    _requireCurrent(ticket, id.partition);
    for (final kind in MasterDatasetKind.values) {
      final count = await _count(_payloadTable(kind), _generationPredicate, gen);
      _requireCurrent(ticket, id.partition);
      if (count != bundle.datasets[kind]!.manifest.recordCount) {
        throw StateError('Master fixture payload count mismatch.');
      }
    }
  }


  /// Reads exactly one pinned pointer and all four manifests/payloads in
  /// one serialized transaction. Ok(null) is genuine absence, never denial
  /// or malformed/incomplete data. No previous-generation fallback.
  Future<Result<MasterCacheReceipt?>> readActive(
    WorkspaceTicket ticket, MasterBundlePartition partition,
  ) async {
    if (_reviewRequired) return const Result.error(StorageFailure());
    if (!_current(ticket, partition)) {
      return const Result.error(AuthorizationFailure());
    }
    if (_pending != null) return const Result.error(InvalidOperationFailure());
    _receipt = null;
    final settled = Completer<void>();
    _pending = settled;
    try {
      final bundle = await _db.transaction(() async {
        _requireCurrent(ticket, partition);
        await MasterFixtureIntegrity.requireBinding(_db, partition);
        _requireCurrent(ticket, partition);
        final pointer = await _pointer(partition);
        _requireCurrent(ticket, partition);
        if (pointer == null) {
          await MasterFixtureIntegrity.requireAbsent(_db, partition);
          _requireCurrent(ticket, partition);
          return null;
        }
        final identity = MasterBundleIdentity(
          partition: partition, generationId: pointer,
        );
        final gen = [..._scopeKey(partition), pointer];
        if (await _count('master_bundle_generations', _generationPredicate, gen) != 1) {
          throw StateError('Missing master fixture generation.');
        }
        _requireCurrent(ticket, partition);
        final manifestRows = await _db.customSelect(
          'SELECT * FROM master_dataset_manifests WHERE $_generationPredicate LIMIT 5',
          variables: gen.map(Variable<String>.new).toList(),
        ).get();
        _requireCurrent(ticket, partition);
        if (manifestRows.length != MasterDatasetKind.values.length) {
          throw StateError('Incomplete master fixture manifests.');
        }
        final observations = <MasterDatasetObservation>[];
        var bytes = 0;
        for (final kind in MasterDatasetKind.values) {
          final raw = manifestRows.singleWhere((row) => row.data['dataset_kind'] == kind.name);
          final manifest = MasterBundleRecordDecoder.manifest(raw.data, identity, kind);
          final table = _payloadTable(kind);
          final count = await _count(table, _generationPredicate, gen);
          _requireCurrent(ticket, partition);
          if (count != manifest.recordCount) {
            throw StateError('Master fixture payload count mismatch.');
          }
          final rows = <MasterBundleRow>[];
          // Local query batches, not a new server pagination contract.
          while (rows.length < count) {
            final remaining = count - rows.length;
            final size = remaining < 50 ? remaining : 50;
            final batch = await _db.customSelect(
              'SELECT * FROM $table WHERE $_generationPredicate '
              'ORDER BY record_id LIMIT ? OFFSET ?',
              variables: [...gen.map(Variable<String>.new),
                Variable<int>(size), Variable<int>(rows.length)],
            ).get();
            _requireCurrent(ticket, partition);
            if (batch.length != size) {
              throw StateError('Master fixture read count mismatch.');
            }
            for (final raw in batch) {
              final row = MasterBundleRecordDecoder.payload(raw.data, identity, kind);
              bytes += row.logicalBytes;
              if (bytes > MasterBundleLimits.maxLogicalPayloadBytes) {
                throw StateError('Master fixture read budget exceeded.');
              }
              rows.add(row);
            }
          }
          observations.add(MasterDatasetObservation(manifest: manifest, rows: rows));
        }
        final reconstructed = MasterBundle(identity: identity, datasets: observations);
        _requireCurrent(ticket, partition);
        return reconstructed;
      });
      await _beforeReadReturn?.call();
      _requireCurrent(ticket, partition);
      if (bundle == null) return const Result.ok(null);
      final receipt = MasterCacheReceipt._(bundle);
      _receipt = receipt;
      return Result.ok(receipt);
    } on _Revoked {
      return const Result.error(CancelledFailure());
    } on Object {
      // Even a simultaneous revoke must not mask an actual storage fault.
      _reviewRequired = true;
      revoke();
      return const Result.error(StorageFailure());
    } finally {
      _pending = null;
      settled.complete();
    }
  }

  /// Synchronous projection check. Only the latest receipt from this owner
  /// can be used, under the exact current ticket. A new read, refresh,
  /// activation or revoke clears it. No payload for stale/unknown freshness.
  MasterCacheProjection project(
    WorkspaceTicket ticket, MasterCacheReceipt receipt, {required DateTime? now},
  ) {
    if (_pending != null || !identical(receipt, _receipt) ||
        !_current(ticket, receipt.identity.partition)) {
      return const MasterCacheProjection._(MasterProjectionStatus.denied);
    }
    if (now != null && now.isBefore(receipt.observedThrough)) {
      _clockUncertain = true;
    }
    if (!_observeClock(now)) {
      return const MasterCacheProjection._(MasterProjectionStatus.unknownFreshness);
    }
    final freshness = MasterFreshnessPolicy.evaluate(
      receipt._bundle, now: now, fixtureMaximumAge: _fixtureMaximumAge,
    );
    return switch (freshness) {
      MasterFreshness.unknown =>
        const MasterCacheProjection._(MasterProjectionStatus.unknownFreshness),
      MasterFreshness.stale =>
        const MasterCacheProjection._(MasterProjectionStatus.stale),
      MasterFreshness.freshCandidate =>
        MasterCacheProjection._(MasterProjectionStatus.freshCandidate, receipt._bundle),
    };
  }

  /// Explicitly test-only metadata inspection even after revocation/review.
  /// Never exposes rows, grants access, clears review, or repairs anything.
  /// Serialized with publication/close. Real store must not expose this.
  Future<MasterPublicationAudit> auditForTest(MasterBundlePartition partition) async {
    if (_closing || _pending != null ||
        partition.binding != MasterBundleDatabase.fixtureBinding) {
      throw StateError('Master fixture diagnostic unavailable.');
    }
    final settled = Completer<void>();
    _pending = settled;
    try {
      return await _db.transaction(() async {
        final pointer = await _pointer(partition);
        final key = _scopeKey(partition);
        final generations = await _count('master_bundle_generations', _scopePredicate, key);
        final manifests = await _count('master_dataset_manifests', _scopePredicate, key);
        final counts = <MasterDatasetKind, int>{};
        for (final kind in MasterDatasetKind.values) {
          counts[kind] = await _count(_payloadTable(kind), _scopePredicate, key);
        }
        return MasterPublicationAudit(
          activeGeneration: pointer, generationCount: generations,
          manifestCount: manifests, recordCounts: counts,
        );
      });
    } finally {
      _pending = null;
      settled.complete();
    }
  }
}
