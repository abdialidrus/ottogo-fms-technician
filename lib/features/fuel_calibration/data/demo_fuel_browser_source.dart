import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../domain/fuel_calibration.dart';
import '../../../domain/vehicle_download.dart';
import '../../device_assignment/data/demo_vehicle_operations.dart';
import '../domain/fuel_browser_source.dart';
import '../domain/fuel_read_repository.dart';
import 'demo_fuel_snapshot.dart';

/// Shared fabricated records; review always observes the unchanged fixture.
final class DemoFuelBrowserSource implements FuelBrowserSource {
  DemoFuelBrowserSource(this.catalog) {
    _snapshots = Map.unmodifiable({
      for (final vehicle in catalog.vehicles)
        vehicle.id: demoFuelSnapshot(catalog.workspace, vehicle),
    });
  }
  final DemoVehicleOperations catalog;
  late final Map<String, FuelCalibrationSnapshot> _snapshots;
  @override
  VehicleWorkspace get workspace => catalog.workspace;
  @override
  bool get isCurrent => true;
  @override
  Future<Result<List<FuelCalibration>>> list(String vehicleId) async {
    final snapshot = _snapshots[vehicleId];
    return snapshot == null ? const Result.error(NotFoundFailure())
      : Result.ok(List.unmodifiable([snapshot.calibration]));
  }
  @override
  Future<Result<FuelCalibrationSnapshot>> snapshot(FuelSelection selection) async {
    final value = _snapshots[selection.vehicleId];
    return value == null || value.calibration.id != selection.calibrationId
      ? const Result.error(NotFoundFailure()) : Result.ok(value);
  }
}
