import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';
import 'meter_intent.dart';

/// All data is caller-supplied observation. Neither online freshness nor
/// authorization is implied by workspace membership.
final class MeterIntentContext {
  const MeterIntentContext({
    required this.workspace, required this.vehicle,
    required this.meter, required this.recordedAt,
  });
  final VehicleWorkspace workspace;
  final Vehicle vehicle;
  final VehicleMeter meter;
  final DateTime recordedAt;
}

Failure? _validate(MeterIntentContext context) {
  if (!context.workspace.includes(context.vehicle) ||
      context.meter.vehicleId != context.vehicle.id) {
    return const AuthorizationFailure();
  }
  if (!context.vehicle.active) return const InvalidOperationFailure();
  return null;
}

final class RecordCalibrationParams {
  const RecordCalibrationParams({
    required this.context, required this.kind,
    required this.value, required this.measuredAt,
  });
  final MeterIntentContext context;
  final MeterKind kind;
  final double value;
  final DateTime measuredAt;
}

final class RecordCalibrationIntent
    implements UseCase<CalibrationIntent, RecordCalibrationParams> {
  const RecordCalibrationIntent();

  @override
  Future<Result<CalibrationIntent>> call(RecordCalibrationParams params) async {
    final context = params.context;
    final failure = _validate(context);
    if (failure != null) return Result.error(failure);
    final previous = switch (params.kind) {
      MeterKind.hourMeter => context.meter.hourMeter,
      MeterKind.odometer => context.meter.currentOdometerKm,
    };
    try {
      final observation = MeterObservation(
        vehicleId: context.vehicle.id, organizationId: context.vehicle.organizationId,
        kind: params.kind, value: params.value, measuredAt: params.measuredAt.toUtc(),
        previousValue: previous,
      );
      return Result.ok(CalibrationIntent(
        workspace: context.workspace, vehicleId: context.vehicle.id,
        expectedDeviceId: context.vehicle.device?.id, baseline: context.meter,
        recordedAt: context.recordedAt.toUtc(), observation: observation,
      ));
    } on ArgumentError {
      return Result.error(ValidationFailure({'meter': ['invalid']}));
    }
  }
}

final class RecordMeterUpdateParams {
  const RecordMeterUpdateParams({required this.context, required this.proposal});
  final MeterIntentContext context;
  final MeterUpdateRequest proposal;
}

/// Full documented PUT shape supplied explicitly, not calculated or filled
/// from nulls. No assumption about partial-update or anchor semantics.
final class RecordMeterUpdateIntent
    implements UseCase<MeterUpdateIntent, RecordMeterUpdateParams> {
  const RecordMeterUpdateIntent();

  @override
  Future<Result<MeterUpdateIntent>> call(RecordMeterUpdateParams params) async {
    final context = params.context;
    final failure = _validate(context);
    if (failure != null) return Result.error(failure);
    return Result.ok(MeterUpdateIntent(
      workspace: context.workspace, vehicleId: context.vehicle.id,
      expectedDeviceId: context.vehicle.device?.id, baseline: context.meter,
      recordedAt: context.recordedAt.toUtc(), proposal: params.proposal,
    ));
  }
}
