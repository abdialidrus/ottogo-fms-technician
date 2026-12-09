import '../../../core/domain/result/result.dart';
import '../../../domain/device_assignment.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';

/// Separate observed vehicle and meter data. The observation window is not
/// atomic server state, permission, device execution or CAS evidence.
final class VehicleOperationsObservation {
  VehicleOperationsObservation({required this.workspace, required this.vehicle,
    required this.meter, required this.observedAt}) {
    if (!workspace.includes(vehicle) || vehicle.id.trim().isEmpty ||
        meter.vehicleId != vehicle.id || !observedAt.isUtc) {
      throw ArgumentError('Invalid vehicle operations observation.');
    }
  }
  final VehicleWorkspace workspace;
  final Vehicle vehicle;
  final VehicleMeter meter;
  final DateTime observedAt;
}

abstract interface class VehicleOperationsReadSource {
  VehicleWorkspace get workspace;
  bool get isCurrent;
  Future<Result<VehicleOperationsObservation>> observe(String vehicleId);
  Future<Result<AdjustmentHistory>> adjustments(String vehicleId);
  Future<Result<DeviceAssignmentHistory>> history(String vehicleId);
}
