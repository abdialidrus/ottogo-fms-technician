import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import 'inventory_candidate_generation.dart';
import 'inventory_candidate_limits.dart';
import 'inventory_candidate_ports.dart';
import 'inventory_candidate_rows.dart';
import 'inventory_stage_pages.dart';

final class _Abort implements Exception {
  const _Abort(this.failure);
  final Failure failure;
}

/// In-memory fabricated staging only. Request echoes are not authenticated
/// provenance. Single in-flight stage per instance across both kinds.
/// Future E owner must independently enforce admission and publication.
final class SyntheticInventoryStagedRefresh implements SyntheticInventoryStageSource {
  SyntheticInventoryStagedRefresh({
    required InventoryCandidatePartition partition,
    required WorkspaceAdmission admission,
    required WorkspaceTicket ticket,
    required SyntheticInventoryPageSource source,
    required DateTime Function() clock,
  }) : _partition = partition, _admission = admission, _ticket = ticket,
       _source = source, _clock = clock;

  final InventoryCandidatePartition _partition;
  final WorkspaceAdmission _admission;
  final WorkspaceTicket _ticket;
  final SyntheticInventoryPageSource _source;
  final DateTime Function() _clock;
  void Function()? _cancel;
  bool _revoked = false;
  bool _clockUncertain = false;
  DateTime? _highWater;

  bool _current(InventoryGenerationIdentity identity) =>
      !_revoked && identity.partition == _partition &&
      _admission.accepts(_ticket, _partition.workspace);

  void revoke() {
    _revoked = true;
    _cancel?.call();
  }

  void _guard(InventoryGenerationIdentity identity) {
    if (!_current(identity)) {
      _cancel?.call();
      throw const _Abort(CancelledFailure());
    }
  }

  DateTime _observe(InventoryGenerationIdentity identity) {
    _guard(identity);
    final now = _clock();
    _guard(identity);
    if (!now.isUtc || (_highWater != null && now.isBefore(_highWater!))) {
      _clockUncertain = true;
    }
    if (_clockUncertain) throw const _Abort(SecurityFailure());
    _highWater = now;
    return now;
  }

  Future<T> _fetch<T>(
    InventoryGenerationIdentity identity, Future<Result<T>> Function() fetch,
  ) async {
    _guard(identity);
    final result = await fetch();
    _guard(identity);
    if (result is Err<T>) {
      // Observe failed completion too. A clock fault supersedes the source
      // failure; never renew the retained generation's observation interval.
      _observe(identity);
      throw _Abort(result.failure);
    }
    return (result as Ok<T>).value;
  }

  @override
  Future<Result<InventoryCandidateGeneration>> stage(InventoryGenerationIdentity identity) async {
    if (!_current(identity)) return const Result.error(AuthorizationFailure());
    if (_cancel != null) return const Result.error(InvalidOperationFailure());
    if (_clockUncertain) return const Result.error(SecurityFailure());
    final (signal, cancel) = InventoryStageCancellation.create();
    _cancel = cancel;
    try {
      final generation = switch (identity.kind) {
        InventoryGenerationKind.vehicle => await _vehicles(identity, signal),
        InventoryGenerationKind.gps => await _gps(identity, signal),
      };
      _guard(identity);
      return Result.ok(generation);
    } on _Abort catch (abort) {
      if (!_current(identity)) {
        cancel();
        return const Result.error(CancelledFailure());
      }
      return Result.error(abort.failure);
    } on ArgumentError {
      if (!_current(identity)) {
        cancel();
        return const Result.error(CancelledFailure());
      }
      return const Result.error(InvalidResponseFailure());
    } on Object {
      if (!_current(identity)) {
        cancel();
        return const Result.error(CancelledFailure());
      }
      rethrow;
    } finally {
      _cancel = null;
    }
  }

  static int _addBytes(int total, int next) {
    final bytes = total + next;
    if (bytes > InventoryCandidateLimits.maxLogicalBytes) {
      throw const _Abort(InvalidOperationFailure());
    }
    return bytes;
  }

  Future<InventoryVehicleGeneration> _vehicles(
    InventoryGenerationIdentity identity, InventoryStageCancellation signal,
  ) async {
    final from = _observe(identity);
    final rows = <InventoryVehicleRow>[];
    final seen = <String>{};
    final workspace = identity.partition.workspace;
    int? total;
    var effective = InventoryCandidateLimits.vehiclePageSize;
    var bytes = 0;
    for (var n = 1; n <= InventoryCandidateLimits.maxPages; n++) {
      final request = InventoryPageRequest(identity: identity, page: n, limit: effective);
      final page = await _fetch(identity, () => _source.vehicles(request, signal));
      final through = _observe(identity);
      if (!identical(page.request, request) || page.page != n ||
          page.limit < 1 || page.limit > effective || page.total < 0) {
        throw const _Abort(InvalidResponseFailure());
      }
      if (total != null && (page.total != total || page.limit != effective)) {
        throw const _Abort(ConflictFailure());
      }
      total ??= page.total;
      effective = page.limit;
      if (total > InventoryCandidateLimits.maxRecords ||
          total > InventoryCandidateLimits.maxPages * effective) {
        throw const _Abort(InvalidOperationFailure());
      }
      final remaining = total - rows.length;
      if (remaining < 0 || page.rows.length != (remaining < effective ? remaining : effective)) {
        throw const _Abort(ConflictFailure());
      }
      for (final row in page.rows) {
        if (row.organizationId != workspace.organizationId ||
            !row.groupIds.contains(workspace.groupId)) {
          throw const _Abort(AuthorizationFailure());
        }
        if (!seen.add(row.id)) throw const _Abort(ConflictFailure());
        bytes = _addBytes(bytes, row.logicalBytes);
        rows.add(row);
      }
      if (rows.length == total) {
        return InventoryVehicleGeneration(
          manifest: InventoryVehicleManifest(identity: identity,
            interval: InventoryObservationInterval(from: from, through: through),
            expectedTotal: total, recordCount: rows.length,
            pageCount: n, effectivePageSize: effective),
          rows: rows,
        );
      }
    }
    throw const _Abort(InvalidOperationFailure());
  }

  InventoryGpsRow _minimize(
    InventoryGenerationIdentity identity, InventoryGpsObservation raw,
  ) {
    final workspace = identity.partition.workspace;
    final seen = <String>{};
    InventoryGpsGroup? matching;
    for (final group in raw.groups) {
      if (!seen.add(group.id)) throw const _Abort(ConflictFailure());
      // Conservative fixture: refuse cross-org membership entirely rather
      // than guessing whether a multi-organization device is authorized.
      if (group.organizationId != workspace.organizationId) {
        throw const _Abort(AuthorizationFailure());
      }
      if (group.id == workspace.groupId) matching = group;
    }
    if (matching == null || !matching.active) {
      throw const _Abort(AuthorizationFailure());
    }
    return InventoryGpsRow(id: raw.id, active: raw.active, group: matching,
      externalId: raw.externalId, dataSourceId: raw.dataSourceId,
      simNumber: raw.simNumber, model: raw.model, protocol: raw.protocol,
      isPlugAndPlay: raw.isPlugAndPlay, createdAt: raw.createdAt, updatedAt: raw.updatedAt);
  }

  Future<InventoryGpsGeneration> _gps(
    InventoryGenerationIdentity identity, InventoryStageCancellation signal,
  ) async {
    final from = _observe(identity);
    final byId = <String, InventoryGpsRow>{};
    var bytes = 0;
    for (var n = 1; n <= InventoryCandidateLimits.maxPages; n++) {
      final request = InventoryPageRequest(identity: identity, page: n,
        limit: InventoryCandidateLimits.gpsPageSize);
      final page = await _fetch(identity, () => _source.devices(request, signal));
      final through = _observe(identity);
      if (!identical(page.request, request)) throw const _Abort(InvalidResponseFailure());
      if (page.rows.isEmpty) {
        final unassignedFrom = _observe(identity);
        final summaryRequest = InventoryUnassignedRequest(identity);
        final response = await _fetch(identity, () => _source.unassigned(summaryRequest, signal));
        final unassignedThrough = _observe(identity);
        if (!identical(response.request, summaryRequest)) {
          throw const _Abort(InvalidResponseFailure());
        }
        final evidence = <InventoryUnassignedEvidence>[];
        final summaryIds = <String>{};
        for (final summary in response.rows) {
          // Validate every fabricated summary, including non-intersecting
          // IDs, before minimization. No foreign IDs retained.
          if (!summaryIds.add(summary.id)) throw const _Abort(ConflictFailure());
          final full = byId[summary.id];
          if (full == null) continue;
          final InventoryUnassignedEvidence membership;
          try {
            membership = InventoryUnassignedEvidence.fromSummary(device: full,
              deviceId: summary.id, active: summary.active, externalId: summary.externalId,
              simNumber: summary.simNumber, model: summary.model, protocol: summary.protocol);
          } on ArgumentError {
            throw const _Abort(ConflictFailure());
          }
          bytes = _addBytes(bytes, membership.logicalBytes);
          evidence.add(membership);
        }
        return InventoryGpsGeneration(
          manifest: InventoryGpsManifest(identity: identity,
            listInterval: InventoryObservationInterval(from: from, through: through),
            unassignedInterval: InventoryObservationInterval(from: unassignedFrom,
              through: unassignedThrough),
            recordCount: byId.length, pageCount: n, unassignedCount: evidence.length,
            observedTerminalEmpty: true),
          rows: byId.values, unassigned: evidence,
        );
      }
      // A nonempty final allowed page has no terminal evidence.
      if (n == InventoryCandidateLimits.maxPages) {
        throw const _Abort(InvalidOperationFailure());
      }
      for (final raw in page.rows) {
        if (byId.length >= InventoryCandidateLimits.maxRecords) {
          throw const _Abort(InvalidOperationFailure());
        }
        if (byId.containsKey(raw.id)) throw const _Abort(ConflictFailure());
        final row = _minimize(identity, raw);
        bytes = _addBytes(bytes, row.logicalBytes);
        byId[row.id] = row;
      }
    }
    throw const _Abort(InvalidOperationFailure());
  }
}
