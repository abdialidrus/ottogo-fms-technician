import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';

/// Local observation/explicit update proposal only. The baseline captures
/// the actual observed values; never synthesize missing meter values.
sealed class MeterIntent {
  const MeterIntent({
    required this.workspace, required this.vehicleId,
    required this.expectedDeviceId, required this.baseline,
    required this.recordedAt,
  });
  final VehicleWorkspace workspace;
  final String vehicleId;
  final String? expectedDeviceId;
  final VehicleMeter baseline;
  final DateTime recordedAt;
}

final class CalibrationIntent extends MeterIntent {
  const CalibrationIntent({
    required super.workspace, required super.vehicleId,
    required super.expectedDeviceId, required super.baseline,
    required super.recordedAt, required this.observation,
  });
  final MeterObservation observation;
}

final class MeterUpdateIntent extends MeterIntent {
  const MeterUpdateIntent({
    required super.workspace, required super.vehicleId,
    required super.expectedDeviceId, required super.baseline,
    required super.recordedAt, required this.proposal,
  });
  final MeterUpdateRequest proposal;
}

enum MeterIntentReview {
  scopeMismatch, inactiveVehicle, changedAssignment, changedBaseline, reviewRequired,
}

/// Compare exact observed fields (including nullable values and timestamps).
/// Matching observations cannot prove freshness, CAS, or permission to write.
MeterIntentReview reviewMeterIntent({
  required MeterIntent intent, required VehicleWorkspace workspace,
  required Vehicle vehicle, required VehicleMeter meter,
}) {
  if (!workspace.matches(intent.workspace) || !workspace.includes(vehicle) ||
      vehicle.id != intent.vehicleId || meter.vehicleId != intent.vehicleId ||
      intent.baseline.vehicleId != intent.vehicleId) {
    return MeterIntentReview.scopeMismatch;
  }
  if (!vehicle.active) return MeterIntentReview.inactiveVehicle;
  if (vehicle.device?.id != intent.expectedDeviceId) {
    return MeterIntentReview.changedAssignment;
  }
  final base = intent.baseline;
  if (base.hourMeter != meter.hourMeter ||
      base.hourMeterUpdatedAt != meter.hourMeterUpdatedAt ||
      base.odometerBaseKm != meter.odometerBaseKm ||
      base.hourMeterBase != meter.hourMeterBase ||
      base.currentOdometerKm != meter.currentOdometerKm ||
      base.deviceDistanceBaseKm != meter.deviceDistanceBaseKm ||
      base.odometerSource != meter.odometerSource ||
      base.updatedAt != meter.updatedAt) {
    return MeterIntentReview.changedBaseline;
  }
  return MeterIntentReview.reviewRequired;
}
