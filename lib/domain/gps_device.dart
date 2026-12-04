import 'master_data.dart';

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

/// Full device and lightweight unassigned entry are different contracts.
class DeviceGroup {
  const DeviceGroup({required this.id, required this.organizationId, required this.active,
    this.name, this.code});
  final String id, organizationId;
  final bool active;
  final String? name, code;
}
class GpsDevice implements MasterRecord {
  GpsDevice({required this.summary, required Iterable<DeviceGroup> groups,
    this.simNumber, this.notes, this.createdAt, this.updatedAt, this.editedBy})
    : groups = List.unmodifiable(groups);
  final VehicleDeviceSummary summary;
  final List<DeviceGroup> groups;
  final String? simNumber, notes, editedBy;
  final DateTime? createdAt, updatedAt;
  @override
  String get id => summary.id;
  bool get active => summary.active;
  String? get externalId => summary.externalId;
}
class UnassignedDevice implements MasterRecord {
  const UnassignedDevice({required this.id, required this.active, this.externalId,
    this.simNumber, this.model, this.protocol});
  @override
  final String id;
  final bool active;
  final String? externalId, simNumber, model, protocol;
}
enum DeviceFailureKind { invalidResponse, badRequest, notFound, scopeMismatch,
  inconsistentPage, downloadLimit, paginationUnverified }
class DeviceFailure implements Exception {
  const DeviceFailure(this.kind);
  final DeviceFailureKind kind;
}
class DeviceQuery {
  DeviceQuery({required this.page, required this.groupId}) {
    if (groupId.trim().isEmpty) throw ArgumentError('Explicit group required.');
  }
  final PageRequest page;
  final String groupId;
  Map<String, Object> toQuery() => {
    ...page.toQuery(sortFields: {'created_at','updated_at','external_id','sim_number',
      'model','protocol','active','is_plug_and_play'}, supportsActive: false),
    'groupId': groupId,
  };
}
/// No fabricated total or server page/limit.
class DevicePage {
  DevicePage({required this.request, required Iterable<GpsDevice> items})
    : items = List.unmodifiable(items);
  final PageRequest request;
  final List<GpsDevice> items;
}
class DeviceScope {
  DeviceScope({required this.account, required this.organizationId, required this.groupId}) {
    if (organizationId.trim().isEmpty || groupId.trim().isEmpty) {
      throw ArgumentError('Explicit organization and group required.');
    }
  }
  final MasterScope account;
  final String organizationId, groupId;
  bool matches(DeviceScope other) => account.matches(other.account) &&
    organizationId == other.organizationId && groupId == other.groupId;
  // Provisional restrictive client policy, not a backend authorization grant.
  bool includes(GpsDevice d) => d.groups.any((g) =>
    g.id == groupId && g.organizationId == organizationId && g.active);
}
abstract interface class DeviceReadRemote {
  Future<DevicePage> devices(DeviceQuery query);
  Future<GpsDevice> device(String id);
  /// Only return candidate IDs intersecting the caller's validated full inventory.
  Future<List<UnassignedDevice>> unassigned(Set<String> knownScopedIds);
}
enum DeviceAssignmentEvidence { unknown, observedAssigned, observedUnassigned, conflict }

/// Snapshot evidence only, not a claim of current physical or server state.
DeviceAssignmentEvidence assignmentEvidence(String id, {required Set<String> assignedIds,
  required Set<String> unassignedIds}) {
  final assigned = assignedIds.contains(id), unassigned = unassignedIds.contains(id);
  if (assigned && unassigned) return DeviceAssignmentEvidence.conflict;
  if (assigned) return DeviceAssignmentEvidence.observedAssigned;
  if (unassigned) return DeviceAssignmentEvidence.observedUnassigned;
  return DeviceAssignmentEvidence.unknown;
}
/// Match an explicit external ID literally (after trimming scan whitespace).
/// No IMEI interpretation, case folding, numeric coercion or automatic selection.
List<GpsDevice> externalIdMatches(Iterable<GpsDevice> devices, String scanned) {
  final key = scanned.trim();
  if (key.isEmpty) return const [];
  return devices.where((d) => d.externalId == key).toList(growable: false);
}
