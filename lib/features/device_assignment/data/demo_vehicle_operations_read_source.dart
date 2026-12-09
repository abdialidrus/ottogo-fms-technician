import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../domain/device_assignment.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';
import '../domain/vehicle_operations_read_source.dart';
import 'demo_vehicle_operations.dart';

/// Fixed synthetic observations only; refresh never simulates a server write.
final class DemoVehicleOperationsReadSource implements VehicleOperationsReadSource {
  const DemoVehicleOperationsReadSource(this.catalog);
  final DemoVehicleOperations catalog;
  @override
  VehicleWorkspace get workspace => catalog.workspace;
  @override
  bool get isCurrent => true;
  Vehicle? _find(String id) {
    for (final vehicle in catalog.vehicles) {
      if (vehicle.id == id) return vehicle;
    }
    return null;
  }
  @override
  Future<Result<VehicleOperationsObservation>> observe(String vehicleId) async {
    final vehicle = _find(vehicleId);
    if (vehicle == null) return const Result.error(NotFoundFailure());
    return Result.ok(VehicleOperationsObservation(workspace: workspace,
      vehicle: vehicle, meter: vehicle.meter, observedAt: DateTime.utc(2026, 12, 4)));
  }
  @override
  Future<Result<AdjustmentHistory>> adjustments(String vehicleId) async {
    final vehicle = _find(vehicleId);
    return vehicle == null ? const Result.error(NotFoundFailure())
      : Result.ok(catalog.adjustmentHistory(vehicle));
  }
  @override
  Future<Result<DeviceAssignmentHistory>> history(String vehicleId) async {
    final vehicle = _find(vehicleId);
    return vehicle == null ? const Result.error(NotFoundFailure())
      : Result.ok(catalog.history(vehicle));
  }
}
