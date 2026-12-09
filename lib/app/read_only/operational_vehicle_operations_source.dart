import '../../core/domain/failure/failure.dart';
import '../../core/domain/result/result.dart';
import '../../core/session/domain/profile_entitlement_facts.dart';
import '../../domain/device_assignment.dart';
import '../../domain/vehicle.dart';
import '../../domain/vehicle_download.dart';
import '../../features/device_assignment/domain/vehicle_operations_read_source.dart';
import 'operational_read_workspace.dart';

/// Unregistered source. Meter reads require both vehicle and meter grants.
/// History cannot be resolved from an encoded ID until trusted mapping exists.
final class OperationalVehicleOperationsSource implements VehicleOperationsReadSource {
  const OperationalVehicleOperationsSource(this._owner);
  final OperationalReadWorkspace _owner;
  @override
  VehicleWorkspace get workspace => _owner.vehicleWorkspace;
  @override
  bool get isCurrent => _owner.mayExpose(TechnicianOperation.meterRead);
  @override
  Future<Result<VehicleOperationsObservation>> observe(String vehicleId) =>
    _owner.observeVehicleOperations(vehicleId);
  @override
  Future<Result<AdjustmentHistory>> adjustments(String vehicleId) =>
    _owner.adjustmentLogs(vehicleId);
  @override
  Future<Result<DeviceAssignmentHistory>> history(String vehicleId) async =>
    const Result.error(InvalidOperationFailure());
}
