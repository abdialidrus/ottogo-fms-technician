import '../../../domain/fuel_calibration.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';

/// Explicit fabricated baseline for a selected sample vehicle. No network.
FuelCalibrationSnapshot demoFuelSnapshot(VehicleWorkspace workspace, Vehicle vehicle) {
  if (!workspace.includes(vehicle) ||
      !{'demo-assigned', 'demo-unassigned'}.contains(vehicle.id)) {
    throw ArgumentError('Unknown demo fuel target.');
  }
  final at = DateTime.utc(2026, 12, 4);
  final capacity = vehicle.id == 'demo-assigned' ? 200.0 : 120.0;
  final calibrationId = 'demo-fuel-${vehicle.id}';
  final points = [
    for (var i = 0; i < 5; i++)
      FuelCalibrationPoint(id: '$calibrationId-point-$i',
        calibrationId: calibrationId, mv: 500 + i * 750,
        liters: capacity * i / 4, active: true, createdAt: at),
  ];
  return FuelCalibrationSnapshot(workspace: workspace,
    calibration: FuelCalibration(id: calibrationId, vehicleId: vehicle.id,
      vehicle: CalibrationVehicleSummary(id: vehicle.id,
        organizationId: vehicle.organizationId, plateNumber: vehicle.plateNumber,
        name: vehicle.name, active: vehicle.active),
      tankCapacityL: capacity, active: true, createdAt: at, points: points),
    points: points, fetchedAt: at);
}
