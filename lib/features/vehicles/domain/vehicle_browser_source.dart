import '../../../core/domain/result/result.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';

/// Transient read-only source. Implementations own exact scope admission;
/// this interface is not authorization or an offline cache.
abstract interface class VehicleBrowserSource {
  VehicleWorkspace get workspace;
  bool get isCurrent;
  Future<Result<VehicleSnapshot>> list();
  Future<Result<Vehicle>> detail(String id);
  Future<Result<Vehicle>> byPlate(String plate);
}
