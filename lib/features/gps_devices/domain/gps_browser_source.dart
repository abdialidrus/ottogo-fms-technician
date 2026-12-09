import '../../../core/domain/result/result.dart';
import '../../../domain/device_download.dart';
import '../../../domain/gps_device.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';

/// Correlates scoped observations by exact device ID, never external ID,
/// and never converts an unassigned candidate into attachment eligibility.
final class GpsBrowserSnapshot {
  GpsBrowserSnapshot({required this.candidate, this.vehicles}) {
    final scope = candidate.scope;
    final ids = <String>{};
    if (!candidate.devices.every((device) => device.id.trim().isNotEmpty &&
        scope.includes(device) && ids.add(device.id))) {
      throw ArgumentError('Invalid device observation.');
    }
    final unassigned = <String>{};
    if (!candidate.unassigned.every((device) =>
        ids.contains(device.id) && unassigned.add(device.id))) {
      throw ArgumentError('Invalid unassigned observation.');
    }
    final vehicleSnapshot = vehicles;
    if (vehicleSnapshot != null &&
        (!scope.account.matches(vehicleSnapshot.workspace.account) ||
          scope.organizationId != vehicleSnapshot.workspace.organizationId ||
          scope.groupId != vehicleSnapshot.workspace.groupId)) {
      throw ArgumentError('Vehicle observation scope mismatch.');
    }
  }

  final DeviceDownloadCandidate candidate;
  final VehicleSnapshot? vehicles;

  List<Vehicle> linkedVehicles(String id) => List.unmodifiable(
    (vehicles?.vehicles ?? const <Vehicle>[]).where((v) => v.device?.id == id));

  DeviceAssignmentEvidence evidence(String id) {
    final links = linkedVehicles(id);
    if (links.length > 1) return DeviceAssignmentEvidence.conflict;
    return assignmentEvidence(id, assignedIds: links.isEmpty ? const {} : {id},
      unassignedIds: candidate.unassigned.map((d) => d.id).toSet());
  }
}

/// Read-only transient browser boundary. Not a storage or permission grant.
abstract interface class GpsBrowserSource {
  DeviceScope get scope;
  bool get isCurrent;
  Future<Result<GpsBrowserSnapshot>> list();
  Future<Result<GpsDevice>> detail(String id);
}
