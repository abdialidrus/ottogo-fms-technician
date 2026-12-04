import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/domain/usecase/usecase.dart';
import 'package:ottogo_fms_technician/domain/fuel_calibration.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_draft_usecases.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_read_repository.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/presentation/cubit/fuel_draft_cubit.dart';

final class _Load implements UseCase<FuelCalibrationSnapshot, FuelSelection> {
  final calls = <Completer<Result<FuelCalibrationSnapshot>>>[];
  @override
  Future<Result<FuelCalibrationSnapshot>> call(FuelSelection params) {
    final gate = Completer<Result<FuelCalibrationSnapshot>>();
    calls.add(gate);
    return gate.future;
  }
}

FuelCalibrationSnapshot snapshot({double liters = 12.5, bool active = true}) {
  final date = DateTime.utc(2026);
  final p = FuelCalibrationPoint(id: 'p', calibrationId: 'c', mv: 1200,
    liters: liters, active: true, createdAt: date);
  return FuelCalibrationSnapshot(
    workspace: VehicleWorkspace(account: MasterScope(origin: 'https://example.invalid',
      accountId: 'a', scopeKey: 's'), organizationId: 'org'),
    calibration: FuelCalibration(id: 'c', vehicleId: 'v',
      vehicle: const CalibrationVehicleSummary(id: 'v', organizationId: 'org', active: true),
      tankCapacityL: 120, active: active, createdAt: date, points: [p]),
    points: [p], fetchedAt: date,
  );
}

FuelPointDraft edit(String id, {String? target}) => FuelPointDraft(
  localId: id, existingPointId: target, measurement: FuelPointMeasurement(mv: 1300, liters: 15),
);

void main() {
  late _Load load;
  late FuelDraftCubit cubit;
  late FuelCalibrationDraft original;
  late bool current;
  setUp(() {
    load = _Load();
    original = FuelCalibrationDraft(original: snapshot());
    current = true;
    cubit = FuelDraftCubit(initial: original, load: load, isScopeCurrent: () => current);
    addTearDown(() async {
      await cubit.close();
      for (final gate in load.calls) {
        if (!gate.isCompleted) gate.complete(const Result.error(CancelledFailure()));
      }
    });
  });

  test('add, correct and discard preserve original points', () async {
    await cubit.change(original, UpsertFuelPoint(edit('new')));
    await cubit.change(cubit.state.draft, UpsertFuelPoint(edit('correction', target: 'p')));
    expect(cubit.state.draft.additions, hasLength(1));
    expect(cubit.state.draft.corrections.keys, ['p']);
    await cubit.change(cubit.state.draft, const DiscardFuelEdit('correction'));
    expect(cubit.state.draft.corrections, isEmpty);
    expect(cubit.state.draft.original, same(original.original));
    expect(cubit.state.draft.original.points.single.liters, 12.5);
  });

  test('stale dialog and duplicate in-flight edit cannot overwrite newer draft', () async {
    final first = cubit.change(original, UpsertFuelPoint(edit('a')));
    expect(await cubit.change(original, UpsertFuelPoint(edit('b'))), isA<Err<void>>());
    await first;
    expect(await cubit.change(original, UpsertFuelPoint(edit('c'))), isA<Err<void>>());
    expect(cubit.state.draft.edits.single.localId, 'a');
  });

  test('local identity cannot retarget correction or delete original point', () async {
    await cubit.change(original, UpsertFuelPoint(edit('new')));
    final before = cubit.state.draft;
    expect((await cubit.change(before, UpsertFuelPoint(edit('new', target: 'p')))
      as Err<void>).failure, const ConflictFailure());
    expect(await cubit.change(before, const DiscardFuelEdit('p')), isA<Err<void>>());
    expect(cubit.state.draft, same(before));
  });

  test('inactive master cannot be edited', () async {
    final draft = FuelCalibrationDraft(original: snapshot(active: false));
    final result = await const ChangeFuelDraft()(ChangeFuelDraftParams(
      draft: draft, change: UpsertFuelPoint(edit('new'))));
    expect((result as Err<FuelCalibrationDraft>).failure, const InvalidOperationFailure());
  });

  test('review reports changed points without rebasing or losing edits', () async {
    await cubit.change(original, UpsertFuelPoint(edit('new')));
    final before = cubit.state.draft;
    final future = cubit.review();
    expect(await cubit.review(), isA<Err<FuelDraftReview>>());
    expect(await cubit.change(before, const DiscardFuelEdit('new')), isA<Err<void>>());
    load.calls.single.complete(Result.ok(snapshot(liters: 14)));
    expect((await future as Ok<FuelDraftReview>).value, FuelDraftReview.changedPoints);
    expect(cubit.state.draft, same(before));
    expect(cubit.state.draft.original.points.single.liters, 12.5);
  });

  test('matching review is manual only and local change clears prior review', () async {
    final review = cubit.review();
    load.calls.single.complete(Result.ok(snapshot()));
    expect((await review as Ok<FuelDraftReview>).value, FuelDraftReview.manualReviewRequired);
    await cubit.change(original, UpsertFuelPoint(edit('new')));
    expect(cubit.state.review, isNull);
  });

  test('transient review failure preserves draft; revocation blocks editing', () async {
    var review = cubit.review();
    load.calls[0].complete(const Result.error(NetworkFailure()));
    expect(await review, isA<Err<FuelDraftReview>>());
    expect(cubit.state.draft, same(original));
    expect(cubit.state.scopeCurrent, isTrue);
    review = cubit.review();
    current = false;
    load.calls[1].complete(Result.ok(snapshot()));
    expect((await review as Err<FuelDraftReview>).failure, const AuthorizationFailure());
    expect(cubit.state.scopeCurrent, isFalse);
    expect(await cubit.change(original, UpsertFuelPoint(edit('new'))), isA<Err<void>>());
  });

  test('close suppresses late review and rejects new work', () async {
    final review = cubit.review();
    final before = cubit.state;
    await cubit.close();
    load.calls.single.complete(Result.ok(snapshot()));
    expect((await review as Err<FuelDraftReview>).failure, const CancelledFailure());
    expect(cubit.state, same(before));
    expect(await cubit.review(), isA<Err<FuelDraftReview>>());
  });
}
