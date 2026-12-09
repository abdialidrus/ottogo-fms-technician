import '../../core/domain/result/result.dart';
import '../../core/session/domain/profile_entitlement_facts.dart';
import '../../domain/vehicle.dart';
import '../../domain/vehicle_download.dart';
import '../../features/vehicles/domain/vehicle_browser_source.dart';
import 'operational_read_workspace.dart';

/// Not registered. The accepted session owner must synchronously remove and
/// revoke the consuming Cubit on scope/session invalidation. No preview token.
final class OperationalVehicleBrowserSource implements VehicleBrowserSource {
  const OperationalVehicleBrowserSource(this._owner);
  final OperationalReadWorkspace _owner;
  @override
  VehicleWorkspace get workspace => _owner.vehicleWorkspace;
  @override
  bool get isCurrent => _owner.mayExpose(TechnicianOperation.vehicleRead);
  @override
  Future<Result<VehicleSnapshot>> list() => _owner.vehicles();
  @override
  Future<Result<Vehicle>> detail(String id) => _owner.vehicle(id);
  @override
  Future<Result<Vehicle>> byPlate(String plate) => _owner.vehicleByPlate(plate);
}
