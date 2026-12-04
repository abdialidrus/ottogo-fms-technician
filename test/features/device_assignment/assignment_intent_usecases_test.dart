import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/domain/device_assignment.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';
import 'package:ottogo_fms_technician/features/device_assignment/domain/assignment_intent_usecases.dart';

void main() {
  final scope = VehicleWorkspace(account: MasterScope(origin: 'https://example.invalid',
    accountId: 'a', scopeKey: 's'), organizationId: 'org', groupId: 'g');
  Vehicle vehicle({String? device, String org = 'org', bool active = true}) =>
      Vehicle(id: 'v', organizationId: org, active: active, groupIds: ['g'],
        meter: const VehicleMeter(vehicleId: 'v'),
        device: device == null ? null : VehicleDeviceSummary(id: device,
          active: true, sensors: []));
  Future<Result<AssignmentIntent>> record(AssignmentKind kind, Vehicle value,
      {String? next}) => const RecordAssignmentIntent()(RecordAssignmentParams(
    workspace: scope, observedVehicle: value, kind: kind,
    recordedAt: DateTime.utc(2026), newDeviceId: next,
  ));

  test('all four local intents preserve observed expected target', () async {
    for (final (kind, old, next) in <(AssignmentKind, String?, String?)>[
      (AssignmentKind.attach, null, 'new'),
      (AssignmentKind.detach, 'old', null),
      (AssignmentKind.replace, 'old', 'new'),
      (AssignmentKind.syncOdometer, 'old', null),
    ]) {
      final intent = (await record(kind, vehicle(device: old), next: next)
        as Ok<AssignmentIntent>).value;
      expect(intent.expectedDeviceId, old);
      expect(intent.newDeviceId, next);
      expect(intent.kind, kind);
    }
  });

  test('incompatible observed assignment cannot form intent', () async {
    expect((await record(AssignmentKind.attach, vehicle(device: 'old'), next: 'new')
        as Err<AssignmentIntent>).failure, isA<ValidationFailure>());
    expect((await record(AssignmentKind.replace, vehicle(device: 'old'), next: 'old')
        as Err<AssignmentIntent>).failure, isA<ValidationFailure>());
    expect((await record(AssignmentKind.syncOdometer, vehicle())
        as Err<AssignmentIntent>).failure, isA<ValidationFailure>());
  });

  test('foreign and inactive vehicles rejected', () async {
    expect((await record(AssignmentKind.detach, vehicle(org: 'other', device: 'old'))
        as Err<AssignmentIntent>).failure, const AuthorizationFailure());
    expect((await record(AssignmentKind.detach, vehicle(active: false, device: 'old'))
        as Err<AssignmentIntent>).failure, const InvalidOperationFailure());
  });

  test('review preserves original target and never grants execution', () async {
    final intent = (await record(AssignmentKind.replace, vehicle(device: 'old'), next: 'new')
        as Ok<AssignmentIntent>).value;
    Future<AssignmentReview> review(Vehicle value) async =>
      (await const ReviewAssignmentIntent()(ReviewAssignmentParams(
        intent: intent, workspace: scope, observedVehicle: value))
        as Ok<AssignmentReview>).value;
    expect(await review(vehicle(device: 'other')), AssignmentReview.changedAssignment);
    expect(await review(vehicle(device: 'old')), AssignmentReview.reviewRequired);
    expect(intent.expectedDeviceId, 'old');
  });
}
