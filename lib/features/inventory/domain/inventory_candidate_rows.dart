import 'inventory_candidate_limits.dart';

/// List-derived meter references only, never a live reading or receipt.
final class InventoryMeterReference {
  InventoryMeterReference({
    required String vehicleId,
    double? hourMeter,
    DateTime? hourMeterUpdatedAt,
    double? odometerBaseKm,
    double? hourMeterBase,
    double? currentOdometerKm,
    double? deviceDistanceBaseKm,
    String? odometerSource,
    DateTime? updatedAt,
  }) : vehicleId = InventoryCandidateLimits.id(vehicleId),
       hourMeter = InventoryCandidateLimits.number(hourMeter),
       hourMeterUpdatedAt = InventoryCandidateLimits.timestamp(hourMeterUpdatedAt),
       odometerBaseKm = InventoryCandidateLimits.number(odometerBaseKm),
       hourMeterBase = InventoryCandidateLimits.number(hourMeterBase),
       currentOdometerKm = InventoryCandidateLimits.number(currentOdometerKm),
       deviceDistanceBaseKm = InventoryCandidateLimits.number(deviceDistanceBaseKm),
       odometerSource = InventoryCandidateLimits.text(odometerSource),
       updatedAt = InventoryCandidateLimits.timestamp(updatedAt);

  final String vehicleId;
  final double? hourMeter, odometerBaseKm, hourMeterBase, currentOdometerKm,
      deviceDistanceBaseKm;
  final DateTime? hourMeterUpdatedAt, updatedAt;
  final String? odometerSource;

  int get logicalBytes => InventoryCandidateLimits.measure(
    [vehicleId, odometerSource], allowance: 96,
  );

  @override
  String toString() => 'InventoryMeterReference(redacted)';
}

/// Observed nested reference; no FK to an active master bundle.
final class InventoryLabelReference {
  InventoryLabelReference({required String id, String? label})
    : id = InventoryCandidateLimits.id(id),
      label = InventoryCandidateLimits.text(label);

  final String id;
  final String? label;

  int get logicalBytes => InventoryCandidateLimits.measure([id, label], allowance: 16);

  @override
  String toString() => 'InventoryLabelReference(redacted)';
}

final class InventoryDeviceLink {
  InventoryDeviceLink({required String id, String? externalId})
    : id = InventoryCandidateLimits.id(id),
      externalId = InventoryCandidateLimits.text(externalId);

  final String id;
  final String? externalId;

  int get logicalBytes => InventoryCandidateLimits.measure([id, externalId], allowance: 16);

  @override
  String toString() => 'InventoryDeviceLink(redacted)';
}

/// Group IDs are observed membership only, not active-group or permission proof.
final class InventoryVehicleRow {
  InventoryVehicleRow({
    required String id,
    required String organizationId,
    required Iterable<String> groupIds,
    required this.active,
    required this.meter,
    String? plateNumber,
    String? name,
    String? vin,
    this.type,
    this.model,
    this.device,
    String? gpsPlacement,
    String? fuelSource,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : id = InventoryCandidateLimits.id(id),
       organizationId = InventoryCandidateLimits.id(organizationId),
       groupIds = InventoryCandidateLimits.groupIds(groupIds),
       plateNumber = InventoryCandidateLimits.text(plateNumber),
       name = InventoryCandidateLimits.text(name),
       vin = InventoryCandidateLimits.text(vin),
       gpsPlacement = InventoryCandidateLimits.text(gpsPlacement),
       fuelSource = InventoryCandidateLimits.text(fuelSource),
       createdAt = InventoryCandidateLimits.timestamp(createdAt),
       updatedAt = InventoryCandidateLimits.timestamp(updatedAt) {
    if (meter.vehicleId != this.id) {
      throw ArgumentError('Inventory meter reference identity mismatch.');
    }
  }

  final String id, organizationId;
  final List<String> groupIds;
  final bool active;
  final InventoryMeterReference meter;
  final String? plateNumber, name, vin, gpsPlacement, fuelSource;
  final InventoryLabelReference? type, model;
  final InventoryDeviceLink? device;
  final DateTime? createdAt, updatedAt;

  int get logicalBytes => InventoryCandidateLimits.measure(
    [id, organizationId, ...groupIds, plateNumber, name, vin, gpsPlacement, fuelSource],
    allowance: 128 + 16 * groupIds.length,
  ) + meter.logicalBytes + (type?.logicalBytes ?? 0) +
      (model?.logicalBytes ?? 0) + (device?.logicalBytes ?? 0);

  @override
  String toString() => 'InventoryVehicleRow(redacted)';
}

/// Minimized matching group only; raw group uniqueness/contradictions must
/// be validated before minimization by the future page adapter.
final class InventoryGpsGroup {
  InventoryGpsGroup({
    required String id, required String organizationId, required this.active,
  }) : id = InventoryCandidateLimits.id(id),
       organizationId = InventoryCandidateLimits.id(organizationId);

  final String id, organizationId;
  final bool active;

  @override
  String toString() => 'InventoryGpsGroup(redacted)';
}

final class InventoryGpsRow {
  InventoryGpsRow({
    required String id,
    required this.active,
    required this.group,
    String? externalId,
    String? dataSourceId,
    String? simNumber,
    String? model,
    String? protocol,
    this.isPlugAndPlay,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : id = InventoryCandidateLimits.id(id),
       externalId = InventoryCandidateLimits.text(externalId),
       dataSourceId = InventoryCandidateLimits.optionalId(dataSourceId),
       simNumber = InventoryCandidateLimits.text(simNumber),
       model = InventoryCandidateLimits.text(model),
       protocol = InventoryCandidateLimits.text(protocol),
       createdAt = InventoryCandidateLimits.timestamp(createdAt),
       updatedAt = InventoryCandidateLimits.timestamp(updatedAt) {
    if (!group.active) throw ArgumentError('Active matching group required.');
  }

  final String id;
  final bool active;
  final InventoryGpsGroup group;
  final String? externalId, dataSourceId, simNumber, model, protocol;
  final bool? isPlugAndPlay;
  final DateTime? createdAt, updatedAt;

  int get logicalBytes => InventoryCandidateLimits.measure(
    [id, group.id, group.organizationId, externalId, dataSourceId,
      simNumber, model, protocol], allowance: 128,
  );

  @override
  String toString() => 'InventoryGpsRow(redacted)';
}

/// Minimized membership observation. A summary never overwrites full device
/// data. Membership is not assignment eligibility or physical state.
final class InventoryUnassignedEvidence {
  InventoryUnassignedEvidence({required String deviceId, required this.active})
    : deviceId = InventoryCandidateLimits.id(deviceId);

  /// Compare overlapping fields before discarding the summary. Unknown
  /// nullable values do not establish equality or conflict.
  factory InventoryUnassignedEvidence.fromSummary({
    required InventoryGpsRow device,
    required String deviceId,
    required bool active,
    String? externalId,
    String? simNumber,
    String? model,
    String? protocol,
  }) {
    bool conflicts(String? full, String? summary) {
      final value = InventoryCandidateLimits.text(summary);
      return full != null && value != null && full != value;
    }
    if (device.id != InventoryCandidateLimits.id(deviceId) ||
        device.active != active ||
        conflicts(device.externalId, externalId) ||
        conflicts(device.simNumber, simNumber) ||
        conflicts(device.model, model) ||
        conflicts(device.protocol, protocol)) {
      throw ArgumentError('Conflicting inventory summary evidence.');
    }
    return InventoryUnassignedEvidence(deviceId: deviceId, active: active);
  }

  final String deviceId;
  final bool active;

  int get logicalBytes => InventoryCandidateLimits.measure([deviceId], allowance: 16);

  @override
  String toString() => 'InventoryUnassignedEvidence(redacted)';
}
