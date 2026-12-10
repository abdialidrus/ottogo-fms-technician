import '../../core/domain/result/result.dart';
import '../../core/session/domain/profile_entitlement_facts.dart';
import '../../domain/fuel_calibration.dart';
import '../../domain/vehicle_download.dart';
import '../../features/fuel_calibration/domain/fuel_browser_source.dart';
import '../../features/fuel_calibration/domain/fuel_read_repository.dart';
import 'operational_read_workspace.dart';

/// Unregistered; owner denies all operational reads. Snapshot completeness
/// and concurrent-write protection are not established.
final class OperationalFuelBrowserSource implements FuelBrowserSource {
  const OperationalFuelBrowserSource(this._owner);
  final OperationalReadWorkspace _owner;
  @override
  VehicleWorkspace get workspace => _owner.vehicleWorkspace;
  @override
  bool get isCurrent => _owner.mayExpose(TechnicianOperation.fuelRead);
  @override
  Future<Result<List<FuelCalibration>>> list(String vehicleId) =>
    _owner.fuelCalibrations(vehicleId);
  @override
  Future<Result<FuelCalibrationSnapshot>> snapshot(FuelSelection selection) =>
    _owner.fuelSnapshot(selection);
}
