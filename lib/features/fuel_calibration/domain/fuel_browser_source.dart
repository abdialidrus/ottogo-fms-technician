import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/fuel_calibration.dart';
import '../../../domain/vehicle_download.dart';
import 'fuel_read_repository.dart';

/// Transient scoped observations, not a cache, permission or mutation.
abstract interface class FuelBrowserSource {
  VehicleWorkspace get workspace;
  bool get isCurrent;
  Future<Result<List<FuelCalibration>>> list(String vehicleId);
  Future<Result<FuelCalibrationSnapshot>> snapshot(FuelSelection selection);
}

/// Review uses the same source without replacing the original snapshot.
final class ReadFuelBrowserSnapshot implements UseCase<FuelCalibrationSnapshot, FuelSelection> {
  const ReadFuelBrowserSnapshot(this.source);
  final FuelBrowserSource source;
  @override
  Future<Result<FuelCalibrationSnapshot>> call(FuelSelection params) =>
    source.snapshot(params);
}
