import 'inventory_candidate_generation.dart';
import 'inventory_candidate_limits.dart';

enum InventoryAssignmentObservation {
  unknown, observedAssigned, observedUnassigned, conflict,
}

enum InventoryAssignmentConflict {
  multipleVehicleLinks, linkedAndUnassigned, externalIdMismatch,
}

/// Explicit evidence, never eligibility or a dispatchable work baseline.
/// Both generations must have the same exact partition. Freshness and
/// admission are independently enforced by the owner before exposure.
final class InventoryAssignmentEvidence {
  InventoryAssignmentEvidence._({
    required this.vehicleIdentity, required this.gpsIdentity,
    required this.vehicleInterval, required this.gpsListInterval,
    required this.gpsUnassignedInterval,
    required this.deviceId, required this.deviceActive,
    required this.unassignedObserved, required this.observation,
    required List<String> linkedVehicleIds,
    required List<InventoryAssignmentConflict> conflicts,
  }) : linkedVehicleIds = List.unmodifiable(linkedVehicleIds),
       conflicts = List.unmodifiable(conflicts);

  final InventoryGenerationIdentity vehicleIdentity, gpsIdentity;
  final InventoryObservationInterval vehicleInterval, gpsListInterval, gpsUnassignedInterval;
  InventoryCoverage get vehicleCoverage => InventoryCoverage.completeObserved;
  InventoryCoverage get gpsCoverage => InventoryCoverage.unverified;
  final String deviceId;
  final bool? deviceActive;
  bool get deviceObserved => deviceActive != null;
  final bool unassignedObserved;
  final InventoryAssignmentObservation observation;
  final List<String> linkedVehicleIds;
  final List<InventoryAssignmentConflict> conflicts;

  /// Pure candidate classification, not an authorization API.
  static InventoryAssignmentEvidence derive(
    InventoryVehicleGeneration vehicles, InventoryGpsGeneration gps, String deviceId,
  ) {
    if (vehicles.identity.partition != gps.identity.partition) {
      throw ArgumentError('Inventory pair scope mismatch.');
    }
    final target = InventoryCandidateLimits.id(deviceId);
    final device = gps.rows.where((row) => row.id == target).singleOrNull;
    final linked = vehicles.rows.where((row) => row.device?.id == target).toList();
    final unassigned = gps.unassigned.any((e) => e.deviceId == target);
    final externalId = device?.externalId;
    final conflicts = <InventoryAssignmentConflict>[
      if (linked.length > 1) InventoryAssignmentConflict.multipleVehicleLinks,
      if (linked.isNotEmpty && unassigned) InventoryAssignmentConflict.linkedAndUnassigned,
      if (externalId != null && linked.any((row) =>
          row.device!.externalId != null && row.device!.externalId != externalId))
        InventoryAssignmentConflict.externalIdMismatch,
    ];
    return InventoryAssignmentEvidence._(
      vehicleIdentity: vehicles.identity, gpsIdentity: gps.identity,
      vehicleInterval: vehicles.manifest.interval,
      gpsListInterval: gps.manifest.listInterval,
      gpsUnassignedInterval: gps.manifest.unassignedInterval,
      deviceId: target, deviceActive: device?.active,
      unassignedObserved: unassigned,
      linkedVehicleIds: linked.map((row) => row.id).toList()..sort(),
      conflicts: conflicts,
      observation: conflicts.isNotEmpty ? InventoryAssignmentObservation.conflict
          : linked.isNotEmpty ? InventoryAssignmentObservation.observedAssigned
          : unassigned ? InventoryAssignmentObservation.observedUnassigned
          : InventoryAssignmentObservation.unknown,
    );
  }

  @override
  String toString() => 'InventoryAssignmentEvidence(redacted)';
}
