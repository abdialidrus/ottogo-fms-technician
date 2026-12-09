import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';
import '../../device_assignment/data/demo_vehicle_operations.dart';
import '../domain/vehicle_browser_source.dart';

/// Explicit synthetic composition only; no transport or actual account.
final class DemoVehicleBrowserSource implements VehicleBrowserSource {
  const DemoVehicleBrowserSource(this.catalog);
  final DemoVehicleOperations catalog;
  @override
  VehicleWorkspace get workspace => catalog.workspace;
  @override
  bool get isCurrent => true;
  @override
  Future<Result<VehicleSnapshot>> list() async => Result.ok(VehicleSnapshot(
    workspace: workspace, downloadedAt: DateTime.utc(2026, 12, 4),
    vehicles: catalog.vehicles));
  @override
  Future<Result<Vehicle>> detail(String id) async {
    final matches = catalog.vehicles.where((v) => v.id == id).toList();
    return matches.length == 1 ? Result.ok(matches.single)
      : const Result.error(NotFoundFailure());
  }
  @override
  Future<Result<Vehicle>> byPlate(String plate) async {
    final matches = localPlateMatches(catalog.vehicles, workspace.organizationId, plate);
    return switch (matches.length) {
      0 => const Result.error(NotFoundFailure()),
      1 => Result.ok(matches.single),
      _ => const Result.error(ConflictFailure()),
    };
  }
}
