import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';
import 'package:ottogo_fms_technician/features/meter_calibration/domain/meter_intent.dart';
import 'package:ottogo_fms_technician/features/meter_calibration/domain/meter_intent_usecases.dart';

void main() {
  final scope = VehicleWorkspace(account: MasterScope(origin: 'https://example.invalid',
    accountId: 'a', scopeKey: 's'), organizationId: 'org', groupId: 'g');
  const baseline = VehicleMeter(vehicleId: 'v', hourMeter: 10, currentOdometerKm: 500);
  final now = DateTime.utc(2026);
  Vehicle vehicle({String device = 'gps', bool active = true}) => Vehicle(
    id: 'v', organizationId: 'org', active: active, groupIds: ['g'], meter: baseline,
    device: VehicleDeviceSummary(id: device, active: true, sensors: []));
  MeterIntentContext context({VehicleMeter meter = baseline, bool active = true}) =>
      MeterIntentContext(workspace: scope, vehicle: vehicle(active: active),
        meter: meter, recordedAt: now);
  Future<Result<CalibrationIntent>> record(MeterKind kind, double value,
    {MeterIntentContext? input}) => const RecordCalibrationIntent()(
      RecordCalibrationParams(context: input ?? context(), kind: kind, value: value,
        measuredAt: now.subtract(const Duration(hours: 1))));

  test('HM and odometer retain different observed baselines and measurement time', () async {
    final hm = (await record(MeterKind.hourMeter, 12) as Ok<CalibrationIntent>).value;
    final odo = (await record(MeterKind.odometer, 510) as Ok<CalibrationIntent>).value;
    expect(hm.observation.previousValue, 10);
    expect(odo.observation.previousValue, 500);
    expect(hm.observation.measuredAt, now.subtract(const Duration(hours: 1)));
    expect(hm.recordedAt, now);
    expect(odo.expectedDeviceId, 'gps');
  });

  test('missing baseline remains missing and invalid readings rejected', () async {
    final value = (await record(MeterKind.hourMeter, 1,
      input: context(meter: const VehicleMeter(vehicleId: 'v'))) as Ok<CalibrationIntent>).value;
    expect(value.observation.previousValue, isNull);
    for (final reading in [-1.0, double.nan, double.infinity]) {
      expect((await record(MeterKind.hourMeter, reading) as Err<CalibrationIntent>).failure,
        isA<ValidationFailure>());
    }
  });

  test('foreign meter and inactive vehicle rejected', () async {
    expect((await record(MeterKind.odometer, 1,
      input: context(meter: const VehicleMeter(vehicleId: 'other'))) as Err<CalibrationIntent>).failure,
      const AuthorizationFailure());
    expect((await record(MeterKind.odometer, 1, input: context(active: false))
      as Err<CalibrationIntent>).failure, const InvalidOperationFailure());
  });

  test('review detects changes without granting execution on matching baseline', () async {
    final intent = (await record(MeterKind.hourMeter, 12) as Ok<CalibrationIntent>).value;
    MeterIntentReview review(Vehicle v, VehicleMeter m) =>
      reviewMeterIntent(intent: intent, workspace: scope, vehicle: v, meter: m);
    expect(review(vehicle(), baseline), MeterIntentReview.reviewRequired);
    expect(review(vehicle(device: 'other'), baseline), MeterIntentReview.changedAssignment);
    expect(review(vehicle(active: false), baseline), MeterIntentReview.inactiveVehicle);
    expect(review(vehicle(), const VehicleMeter(vehicleId: 'v', hourMeter: 11,
      currentOdometerKm: 500)), MeterIntentReview.changedBaseline);
    expect(review(vehicle(), const VehicleMeter(vehicleId: 'other')), MeterIntentReview.scopeMismatch);
  });

  test('meter update preserves supplied full proposal without calculating anchors', () async {
    final proposal = MeterUpdateRequest(hourMeter: 11, odometerBaseKm: 200,
      hourMeterBase: 3, currentOdometerKm: 505, odometerSource: 'synthetic');
    final result = await const RecordMeterUpdateIntent()(RecordMeterUpdateParams(
      context: context(), proposal: proposal));
    final intent = (result as Ok<MeterUpdateIntent>).value;
    expect(intent.proposal, same(proposal));
    expect(intent.baseline, same(baseline));
    expect(intent.proposal.toJson().keys.toSet(),
      {'hourMeter', 'odometerBaseKm', 'hourMeterBase', 'currentOdometerKm', 'odometerSource'});
  });
}
