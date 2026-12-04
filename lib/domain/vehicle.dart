import 'master_data.dart';

class Vehicle implements MasterRecord {
  Vehicle({required this.id, required this.organizationId, required this.active,
    required Iterable<String> groupIds, required this.meter, this.organization,
    this.plateNumber, this.vin, this.name, this.type, this.model, this.device,
    this.marker, this.gpsPlacement, this.color, this.notes, this.fuelSource,
    this.createdAt, this.updatedAt, this.odometerSync})
    : groupIds = List.unmodifiable(groupIds);
  @override
  final String id;
  final String organizationId;
  final bool active;
  final List<String> groupIds;
  final Organization? organization;
  final String? plateNumber, vin, name, marker, gpsPlacement, color, notes, fuelSource;
  final VehicleType? type;
  final VehicleModel? model;
  final VehicleDeviceSummary? device;
  final VehicleMeter meter;
  final DateTime? createdAt, updatedAt;
  final OdometerSyncSummary? odometerSync;
}

class VehicleDeviceSummary {
  VehicleDeviceSummary({required this.id, required this.active, this.externalId,
    this.dataSourceId, this.model, this.protocol, this.isPlugAndPlay,
    required Iterable<VehicleSensor> sensors, this.config})
    : sensors = List.unmodifiable(sensors);
  final String id;
  final bool active;
  final String? externalId, dataSourceId, model, protocol;
  final bool? isPlugAndPlay;
  final List<VehicleSensor> sensors;
  final VehicleDeviceConfig? config;
}

class VehicleSensor {
  const VehicleSensor({required this.key, required this.enabled, this.slot,
    this.type, this.sensorId, this.label, this.rawLabel});
  final String key;
  final bool enabled;
  final int? slot;
  final String? type, sensorId, label, rawLabel;
}

class TemperatureSlot {
  const TemperatureSlot({required this.slot, this.enabled, this.id, this.label});
  final int slot;
  final bool? enabled;
  final String? id, label;
}

class VehicleDeviceConfig {
  VehicleDeviceConfig({this.fuelAnalogInput, this.cutOffDout,
    required Iterable<TemperatureSlot> temperatureSlots})
    : temperatureSlots = List.unmodifiable(temperatureSlots);
  final int? fuelAnalogInput, cutOffDout;
  final List<TemperatureSlot> temperatureSlots;
}

class OdometerSyncSummary {
  const OdometerSyncSummary({required this.status, this.requestId, this.historyId,
    this.publishedAt, this.respondedAt, this.completedAt});
  final String status;
  final String? requestId, historyId;
  final DateTime? publishedAt, respondedAt, completedAt;
}

class VehicleMeter {
  const VehicleMeter({required this.vehicleId, this.plateNumber, this.name,
    this.hourMeter, this.hourMeterUpdatedAt, this.odometerBaseKm, this.hourMeterBase,
    this.currentOdometerKm, this.deviceDistanceBaseKm, this.odometerSource, this.updatedAt});
  final String vehicleId;
  final String? plateNumber, name, odometerSource;
  final double? hourMeter, odometerBaseKm, hourMeterBase, currentOdometerKm, deviceDistanceBaseKm;
  final DateTime? hourMeterUpdatedAt, updatedAt;
}

class VehicleQuery {
  VehicleQuery({required this.page, required this.organizationId, this.groupId, this.plateNumber}) {
    if (organizationId.trim().isEmpty || (groupId != null && groupId!.trim().isEmpty)) {
      throw ArgumentError('Explicit organization and valid group required.');
    }
  }
  final PageRequest page;
  final String organizationId;
  final String? groupId, plateNumber;
  Map<String, Object> toQuery() => {
    ...page.toQuery(sortFields: {'created_at','updated_at','plate_number','vehicle_number',
      'name','vin','vehicle_type','active','current_odometer_km'}, supportsActive: true),
    'organizationId': organizationId,
    if (groupId != null) 'groupId': groupId!,
    if (plateNumber != null && plateNumber!.trim().isNotEmpty) 'plate_number': plateNumber!,
  };
}

class AdjustmentLog {
  const AdjustmentLog({required this.id, this.editedByEmail, this.createdAt,
    this.oldOdometerKm, this.newOdometerKm, this.oldHourMeter, this.newHourMeter,
    this.oldOdometerBaseKm, this.newOdometerBaseKm,
    this.oldDeviceDistanceBaseKm, this.newDeviceDistanceBaseKm});
  final String id;
  final String? editedByEmail;
  final DateTime? createdAt;
  final double? oldOdometerKm, newOdometerKm, oldHourMeter, newHourMeter,
    oldOdometerBaseKm, newOdometerBaseKm, oldDeviceDistanceBaseKm, newDeviceDistanceBaseKm;
}

/// No documented pagination parameters. A partial response is not a full audit.
class AdjustmentHistory {
  AdjustmentHistory({required this.vehicleId, required this.total, required Iterable<AdjustmentLog> items})
    : items = List.unmodifiable(items);
  final String vehicleId;
  final int total;
  final List<AdjustmentLog> items;
  bool get isComplete => items.length == total;
}

enum VehicleFailureKind { badRequest, notFound, scopeMismatch, invalidResponse, mutationBlocked }
class VehicleFailure implements Exception {
  const VehicleFailure(this.kind);
  final VehicleFailureKind kind;
}

abstract interface class VehicleReadRemote {
  Future<MasterPage<Vehicle>> vehicles(VehicleQuery query);
  Future<Vehicle> vehicle(String id);
  Future<Vehicle> byPlate(String plateNumber);
  Future<VehicleMeter> meter(String id);
  Future<AdjustmentHistory> adjustmentLogs(String id);
}

/// A recorded reading is NOT a queued server calibration. Historical timestamp
/// cannot be transmitted under the current documented request contract.
enum MeterKind { hourMeter, odometer }
class MeterObservation {
  MeterObservation({required this.vehicleId, required this.organizationId,
    required this.kind, required this.value, required this.measuredAt, this.previousValue}) {
    if (vehicleId.trim().isEmpty || organizationId.trim().isEmpty || !value.isFinite || value < 0 ||
        (previousValue != null && (!previousValue!.isFinite || previousValue! < 0))) {
      throw ArgumentError('Invalid meter observation.');
    }
  }
  final String vehicleId, organizationId;
  final MeterKind kind;
  final double value;
  final double? previousValue;
  final DateTime measuredAt;
  double? get difference => previousValue == null ? null : value - previousValue!;
}

/// Exact documented request shapes only. Not dispatched by any current mode.
class MeterUpdateRequest {
  MeterUpdateRequest({required this.hourMeter, required this.odometerBaseKm,
    required this.hourMeterBase, required this.currentOdometerKm, required this.odometerSource}) {
    if ([hourMeter, odometerBaseKm, hourMeterBase, currentOdometerKm].any((n) => !n.isFinite || n < 0) ||
        odometerSource.trim().isEmpty) throw ArgumentError('Invalid meter update.');
  }
  final double hourMeter, odometerBaseKm, hourMeterBase, currentOdometerKm;
  final String odometerSource;
  Map<String, Object> toJson() => {'hourMeter': hourMeter, 'odometerBaseKm': odometerBaseKm,
    'hourMeterBase': hourMeterBase, 'currentOdometerKm': currentOdometerKm, 'odometerSource': odometerSource};
}

class CalibrationRequest {
  CalibrationRequest(this.kind, this.value) {
    if (!value.isFinite || value < 0) throw ArgumentError('Invalid calibration value.');
  }
  final MeterKind kind;
  final double value;
  String get suffix => kind == MeterKind.hourMeter ? 'hourmeter/calibrate' : 'odometer/calibrate';
  Map<String, Object> toJson() => {if (kind == MeterKind.hourMeter) 'hourMeter': value else 'odometerKm': value};
}

class CalibrationResult {
  const CalibrationResult({required this.vehicleId, required this.kind, required this.value,
    required this.calibratedAt, this.plateNumber, this.odometerBaseKm, this.hourMeterBase,
    this.deviceDistanceBaseKm, this.odometerSource, this.odometerAnchorAt});
  final String vehicleId;
  final MeterKind kind;
  final double value;
  final DateTime calibratedAt;
  final String? plateNumber, odometerSource;
  final double? odometerBaseKm, hourMeterBase, deviceDistanceBaseKm;
  final DateTime? odometerAnchorAt;
}

List<Vehicle> localPlateMatches(Iterable<Vehicle> items, String organizationId, String plate) {
  final key = plate.trim().toUpperCase();
  if (key.isEmpty) return const [];
  return items.where((v) => v.organizationId == organizationId &&
    v.plateNumber?.trim().toUpperCase() == key).toList(growable: false);
}
