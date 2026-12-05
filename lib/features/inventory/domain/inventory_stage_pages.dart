import 'dart:async';

import '../../../core/domain/result/result.dart';
import 'inventory_candidate_generation.dart';
import 'inventory_candidate_limits.dart';
import 'inventory_candidate_rows.dart';

/// A unique fabricated request context, not a server-issued cursor.
final class InventoryPageRequest {
  InventoryPageRequest({
    required this.identity, required this.page, required this.limit,
  }) {
    final max = identity.kind == InventoryGenerationKind.vehicle
        ? InventoryCandidateLimits.vehiclePageSize : InventoryCandidateLimits.gpsPageSize;
    if (page < 1 || page > InventoryCandidateLimits.maxPages ||
        limit < 1 || limit > max ||
        (identity.kind == InventoryGenerationKind.gps && limit != max)) {
      throw ArgumentError('Invalid inventory fixture request.');
    }
  }
  final InventoryGenerationIdentity identity;
  final int page, limit;
  @override
  String toString() => 'InventoryPageRequest(redacted)';
}

List<T> _bounded<T>(Iterable<T> rows, int maximum) {
  final copy = <T>[];
  for (final row in rows) {
    if (copy.length >= maximum) throw ArgumentError('Inventory fixture collection exceeds limit.');
    copy.add(row);
  }
  return List.unmodifiable(copy);
}

final class InventoryVehiclePage {
  InventoryVehiclePage({
    required this.request, required this.page, required this.limit,
    required this.total, required Iterable<InventoryVehicleRow> rows,
  }) : rows = _bounded(rows, request.limit);
  final InventoryPageRequest request;
  final int page, limit, total;
  final List<InventoryVehicleRow> rows;
  @override
  String toString() => 'InventoryVehiclePage(redacted)';
}

/// Full fabricated group evidence, before minimization. No raw JSON,
/// unrelated labels or credentials. Scope must be checked by staging.
final class InventoryGpsObservation {
  InventoryGpsObservation({
    required String id, required this.active,
    required Iterable<InventoryGpsGroup> groups,
    String? externalId, String? dataSourceId, String? simNumber,
    String? model, String? protocol, this.isPlugAndPlay,
    DateTime? createdAt, DateTime? updatedAt,
  }) : id = InventoryCandidateLimits.id(id),
       groups = _bounded(groups, InventoryCandidateLimits.maxGroups),
       externalId = InventoryCandidateLimits.text(externalId),
       dataSourceId = InventoryCandidateLimits.optionalId(dataSourceId),
       simNumber = InventoryCandidateLimits.text(simNumber),
       model = InventoryCandidateLimits.text(model),
       protocol = InventoryCandidateLimits.text(protocol),
       createdAt = InventoryCandidateLimits.timestamp(createdAt),
       updatedAt = InventoryCandidateLimits.timestamp(updatedAt);

  final String id;
  final bool active;
  final List<InventoryGpsGroup> groups;
  final String? externalId, dataSourceId, simNumber, model, protocol;
  final bool? isPlugAndPlay;
  final DateTime? createdAt, updatedAt;
  @override
  String toString() => 'InventoryGpsObservation(redacted)';
}

/// Deliberately no total, server page or server effective limit.
final class InventoryGpsPage {
  InventoryGpsPage({required this.request, required Iterable<InventoryGpsObservation> rows})
      : rows = _bounded(rows, request.limit);
  final InventoryPageRequest request;
  final List<InventoryGpsObservation> rows;
  @override
  String toString() => 'InventoryGpsPage(redacted)';
}

/// No scope query or pagination fabricated for the unassigned endpoint.
/// Request context identifies the exact attempted GPS traversal.
final class InventoryUnassignedRequest {
  InventoryUnassignedRequest(this.identity) {
    if (identity.kind != InventoryGenerationKind.gps) {
      throw ArgumentError('GPS fixture request required.');
    }
  }
  final InventoryGenerationIdentity identity;
  @override
  String toString() => 'InventoryUnassignedRequest(redacted)';
}

final class InventoryUnassignedSummary {
  InventoryUnassignedSummary({
    required String id, required this.active, String? externalId,
    String? simNumber, String? model, String? protocol,
  }) : id = InventoryCandidateLimits.id(id),
       externalId = InventoryCandidateLimits.text(externalId),
       simNumber = InventoryCandidateLimits.text(simNumber),
       model = InventoryCandidateLimits.text(model),
       protocol = InventoryCandidateLimits.text(protocol);
  final String id;
  final bool active;
  final String? externalId, simNumber, model, protocol;
  int get logicalBytes => InventoryCandidateLimits.measure(
    [id, externalId, simNumber, model, protocol], allowance: 64,
  );
  @override
  String toString() => 'InventoryUnassignedSummary(redacted)';
}

final class InventoryUnassignedResponse {
  factory InventoryUnassignedResponse({
    required InventoryUnassignedRequest request,
    required Iterable<InventoryUnassignedSummary> rows,
  }) {
    final copy = <InventoryUnassignedSummary>[];
    var bytes = 0;
    for (final row in rows) {
      if (copy.length >= InventoryCandidateLimits.maxRecords) {
        throw ArgumentError('Inventory fixture summary count exceeds limit.');
      }
      bytes += row.logicalBytes;
      if (bytes > InventoryCandidateLimits.maxLogicalBytes) {
        throw ArgumentError('Inventory fixture summary budget exceeded.');
      }
      copy.add(row);
    }
    return InventoryUnassignedResponse._(request, List.unmodifiable(copy));
  }

  const InventoryUnassignedResponse._(this.request, this.rows);
  final InventoryUnassignedRequest request;
  final List<InventoryUnassignedSummary> rows;
  @override
  String toString() => 'InventoryUnassignedResponse(redacted)';
}

/// Only the stage owner receives the cancellation function. Sources can
/// observe the signal, but cannot clear or replace it.
final class InventoryStageCancellation {
  InventoryStageCancellation._();
  final _cancelled = Completer<void>();
  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  static (InventoryStageCancellation, void Function()) create() {
    final signal = InventoryStageCancellation._();
    return (signal, () {
      if (!signal._cancelled.isCompleted) signal._cancelled.complete();
    });
  }
}

abstract interface class SyntheticInventoryPageSource {
  Future<Result<InventoryVehiclePage>> vehicles(
    InventoryPageRequest request, InventoryStageCancellation cancellation,
  );
  Future<Result<InventoryGpsPage>> devices(
    InventoryPageRequest request, InventoryStageCancellation cancellation,
  );
  Future<Result<InventoryUnassignedResponse>> unassigned(
    InventoryUnassignedRequest request, InventoryStageCancellation cancellation,
  );
}
