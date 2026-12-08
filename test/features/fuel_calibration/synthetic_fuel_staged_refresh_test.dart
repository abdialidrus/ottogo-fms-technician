import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/workspace_admission.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_limits.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_snapshot.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_stage_observations.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/synthetic_fuel_staged_refresh.dart';

final anchor = DateTime.utc(2026, 1, 1, 0, 0, 0, 0, 123);

FuelCandidatePartition scope({String epoch = 'epoch-a'}) {
  final binding = FuelCandidatePartition.fixtureBinding;
  return FuelCandidatePartition(binding: binding,
    workspace: WorkspaceIdentity(owner: binding.owner, organizationId: 'org-a',
      groupId: 'group-a', epoch: epoch));
}

FuelCandidateVehicle vehicle({String id = 'v1', String org = 'org-a',
  List<String> groups = const ['group-a'], bool active = true}) =>
    FuelCandidateVehicle(id: id, organizationId: org, groupIds: groups, active: active);

FuelCandidateMaster master({String id = 'c1', String vehicleId = 'v1',
  String org = 'org-a', bool active = true, bool vehicleActive = true}) =>
    FuelCandidateMaster(id: id, vehicleId: vehicleId, nestedVehicleId: vehicleId,
      organizationId: org, active: active, vehicleActive: vehicleActive,
      tankCapacityL: 120, createdAt: anchor, plateNumber: '', vehicleName: null);

FuelCandidatePoint point(String id, {String calibration = 'c1',
  num mv = 1250, num liters = 12.5, bool active = true}) =>
    FuelCandidatePoint(id: id, calibrationId: calibration, active: active,
      createdAt: anchor, measurement: FuelCandidateMeasurement(mv: mv, liters: liters));

FuelVehicleResponse v(FuelObservationRequest request, [FuelCandidateVehicle? row]) =>
    FuelVehicleResponse(request: request, vehicle: row ?? vehicle());

FuelMasterResponse m(FuelObservationRequest request, {FuelCandidateMaster? row,
  Iterable<FuelCandidatePoint> preview = const []}) =>
    FuelMasterResponse(request: request, master: row ?? master(), preview: preview);

FuelPointsResponse p(FuelObservationRequest request,
  [Iterable<FuelCandidatePoint>? rows]) =>
    FuelPointsResponse(request: request, points: rows ?? [point('p1')]);

final class _Source implements SyntheticFuelObservationSource {
  final requests = <FuelObservationRequest>[];
  final signals = <FuelStageCancellation>[];
  FutureOr<Result<FuelVehicleResponse>> Function(FuelObservationRequest)? onVehicle;
  FutureOr<Result<FuelMasterResponse>> Function(FuelObservationRequest)? onMaster;
  FutureOr<Result<FuelPointsResponse>> Function(FuelObservationRequest)? onPoints;

  void _record(FuelObservationRequest request, FuelStageCancellation signal) {
    requests.add(request);
    signals.add(signal);
  }

  @override
  Future<Result<FuelVehicleResponse>> vehicle(
    FuelObservationRequest request, FuelStageCancellation cancellation,
  ) async {
    _record(request, cancellation);
    return onVehicle == null ? Result.ok(v(request)) : await onVehicle!(request);
  }

  @override
  Future<Result<FuelMasterResponse>> master(
    FuelObservationRequest request, FuelStageCancellation cancellation,
  ) async {
    _record(request, cancellation);
    return onMaster == null ? Result.ok(m(request)) : await onMaster!(request);
  }

  @override
  Future<Result<FuelPointsResponse>> points(
    FuelObservationRequest request, FuelStageCancellation cancellation,
  ) async {
    _record(request, cancellation);
    return onPoints == null ? Result.ok(p(request)) : await onPoints!(request);
  }
}

final class _Fixture {
  _Fixture() {
    ticket = admission.activate(partition.workspace);
    refresh = SyntheticFuelStagedRefresh(partition: partition,
      admission: admission, ticket: ticket, source: source,
      clock: () => clock?.call() ?? anchor.add(Duration(microseconds: ticks++)));
  }
  final partition = scope();
  final source = _Source();
  final admission = WorkspaceAdmission();
  late final WorkspaceTicket ticket;
  late final SyntheticFuelStagedRefresh refresh;
  DateTime Function()? clock;
  int ticks = 0;

  FuelSnapshotIdentity identity({String id = 's1', FuelCandidatePartition? selected}) =>
      FuelSnapshotIdentity(target: FuelCandidateTarget(partition: selected ?? partition,
        vehicleId: 'v1', calibrationId: 'c1'), generationId: id);
  Future<Result<FuelCandidateSnapshot>> stage({String id = 's1'}) =>
      refresh.stage(identity(id: id));
}

Failure failure(Result<FuelCandidateSnapshot> result) =>
    (result as Err<FuelCandidateSnapshot>).failure;

void main() {
  test('three sequential phases retain independent intervals and exact measurements', () async {
    final f = _Fixture();
    f.source.onMaster = (r) => Result.ok(m(r, preview: [point('preview')]));
    f.source.onPoints = (r) => Result.ok(p(r, [
      point('p1', mv: 9007199254740993), point('P1', mv: 1250.25, liters: -1.25, active: false),
    ]));
    final result = (await f.stage() as Ok<FuelCandidateSnapshot>).value;
    expect(result.identity, f.identity());
    expect(result.points.keys, ['p1', 'P1']);
    expect(result.points['p1']!.measurement.mv, 9007199254740993);
    expect(result.points['P1']!.measurement.integerMv, isFalse);
    expect(result.points['P1']!.active, isFalse);
    expect(result.master.plateNumber, '');
    expect(result.master.vehicleName, isNull);
    expect(result.manifest.pointCount, 2);
    expect(result.manifest.completenessVerified, isFalse);
    expect(result.manifest.vehicleInterval.from, anchor);
    expect(result.manifest.vehicleInterval.through, anchor.add(const Duration(microseconds: 1)));
    expect(result.manifest.masterInterval.from, anchor.add(const Duration(microseconds: 2)));
    expect(result.manifest.pointsInterval.through, anchor.add(const Duration(microseconds: 5)));
    expect(f.source.requests.map((r) => r.phase), FuelSnapshotPhase.values);
    expect(f.source.requests.map((r) => r.identity), everyElement(f.identity()));
    expect(f.source.requests.toSet(), hasLength(3));
    expect(f.source.signals.toSet(), hasLength(1));
  });

  test('dedicated empty remains empty even with nonempty nested preview', () async {
    final f = _Fixture();
    f.source.onMaster = (r) => Result.ok(m(r, preview: [point('p1')]));
    f.source.onPoints = (r) => Result.ok(p(r, []));
    final result = (await f.stage() as Ok<FuelCandidateSnapshot>).value;
    expect(result.isEmpty, isTrue);
    expect(result.manifest.coverage, FuelPointCoverage.unverified);
  });

  test('preview disagreement is not substituted or interpreted as a revision conflict', () async {
    final f = _Fixture();
    f.source.onMaster = (r) => Result.ok(m(r, preview: [point('p1', liters: 99)]));
    final result = (await f.stage() as Ok<FuelCandidateSnapshot>).value;
    expect(result.points['p1']!.measurement.liters, 12.5);
  });

  test('vehicle target, organization and selected group must match before master request', () async {
    for (final row in [vehicle(id: 'v2'), vehicle(org: 'org-b'), vehicle(groups: ['group-b'])]) {
      final f = _Fixture();
      f.source.onVehicle = (r) => Result.ok(v(r, row));
      expect(failure(await f.stage()), const AuthorizationFailure());
      expect(f.source.requests.map((r) => r.phase), [FuelSnapshotPhase.vehicle]);
    }
  });

  test('master target or organization mismatch stops before dedicated points', () async {
    for (final row in [master(id: 'c2'), master(vehicleId: 'v2'), master(org: 'org-b')]) {
      final f = _Fixture();
      f.source.onMaster = (r) => Result.ok(m(r, row: row));
      expect(failure(await f.stage()), const AuthorizationFailure());
      expect(f.source.requests, hasLength(2));
    }
  });

  test('vehicle active contradiction is conflict but inactive matching observations survive', () async {
    final f = _Fixture();
    f.source.onMaster = (r) => Result.ok(m(r, row: master(vehicleActive: false)));
    expect(failure(await f.stage()), const ConflictFailure());
    expect(f.source.requests, hasLength(2));
    f.source.onVehicle = (r) => Result.ok(v(r, vehicle(active: false)));
    f.source.onMaster = (r) => Result.ok(m(r, row: master(active: false, vehicleActive: false)));
    final result = (await f.stage(id: 's2') as Ok<FuelCandidateSnapshot>).value;
    expect(result.vehicle.active, isFalse);
    expect(result.master.active, isFalse);
    expect(result.master.vehicleActive, isFalse);
  });

  test('malformed nested preview parent and duplicate ID rejected before discard', () async {
    for (final rows in [
      [point('p1', calibration: 'c2')], [point('p1'), point('p1')],
    ]) {
      final f = _Fixture();
      f.source.onMaster = (r) => Result.ok(m(r, preview: rows));
      expect(failure(await f.stage()), rows.length == 1
          ? const InvalidResponseFailure() : const ConflictFailure());
      expect(f.source.requests, hasLength(2));
    }
  });

  test('dedicated point foreign parent and duplicate ID reject whole candidate', () async {
    for (final rows in [
      [point('p1', calibration: 'c2')], [point('p1'), point('p1', active: false)],
    ]) {
      final f = _Fixture();
      f.source.onPoints = (r) => Result.ok(p(r, rows));
      expect(failure(await f.stage()), rows.length == 1
          ? const InvalidResponseFailure() : const ConflictFailure());
      expect(f.source.requests, hasLength(3));
    }
  });

  test('point collection cap is bounded during defensive copy in both responses', () async {
    final f = _Fixture();
    final request = FuelObservationRequest(identity: f.identity(), phase: FuelSnapshotPhase.points);
    final rows = [point('p1')];
    final response = p(request, rows);
    rows.clear();
    expect(response.points, hasLength(1));
    expect(() => response.points.clear(), throwsUnsupportedError);
    var consumed = 0;
    Iterable<FuelCandidatePoint> excessive() sync* {
      for (var i = 0; i < FuelCandidateLimits.maxPoints + 5; i++) {
        consumed++;
        yield point('p-$i');
      }
    }
    expect(() => p(request, excessive()), throwsArgumentError);
    expect(consumed, FuelCandidateLimits.maxPoints + 1);
    consumed = 0;
    f.source.onMaster = (r) => Result.ok(m(r, preview: excessive()));
    expect(failure(await f.stage()), const InvalidResponseFailure());
    expect(consumed, FuelCandidateLimits.maxPoints + 1);
    expect(f.source.requests, hasLength(2));
  });

  test('maximum dedicated count accepted without invented total or completeness', () async {
    final f = _Fixture();
    f.source.onPoints = (r) => Result.ok(p(r,
      Iterable.generate(FuelCandidateLimits.maxPoints, (i) => point('p-$i'))));
    final result = (await f.stage() as Ok<FuelCandidateSnapshot>).value;
    expect(result.points, hasLength(FuelCandidateLimits.maxPoints));
    expect(result.logicalBytes, lessThanOrEqualTo(FuelCandidateLimits.maxSnapshotBytes));
    expect(result.manifest.completenessVerified, isFalse);
    expect(f.source.requests, hasLength(3));
  });

  test('typed failures at each phase stop without retry or partial result', () async {
    for (final phase in FuelSnapshotPhase.values) {
      final f = _Fixture();
      final error = RateLimitFailure(retryAfter: const Duration(seconds: 30));
      switch (phase) {
        case FuelSnapshotPhase.vehicle:
          f.source.onVehicle = (_) => Result.error(error);
        case FuelSnapshotPhase.master:
          f.source.onMaster = (_) => Result.error(error);
        case FuelSnapshotPhase.points:
          f.source.onPoints = (_) => Result.error(error);
      }
      expect(failure(await f.stage()), error);
      expect(f.source.requests, hasLength(phase.index + 1));
    }
  });

  test('old or cross-phase request echo rejected at each phase', () async {
    final f = _Fixture();
    expect(await f.stage(), isA<Ok<FuelCandidateSnapshot>>());
    final old = List.of(f.source.requests);
    f.source.onVehicle = (_) => Result.ok(v(old[0]));
    expect(failure(await f.stage(id: 's2')), const InvalidResponseFailure());
    f.source.onVehicle = null;
    f.source.onMaster = (_) => Result.ok(m(old[0]));
    expect(failure(await f.stage(id: 's3')), const InvalidResponseFailure());
    f.source.onMaster = null;
    f.source.onPoints = (_) => Result.ok(p(old[2]));
    expect(failure(await f.stage(id: 's4')), const InvalidResponseFailure());
  });

  test('foreign epoch and superseded ticket denied without source calls', () async {
    final f = _Fixture();
    expect(failure(await f.refresh.stage(f.identity(selected: scope(epoch: 'epoch-b')))),
        const AuthorizationFailure());
    f.admission.activate(f.partition.workspace);
    expect(failure(await f.stage()), const AuthorizationFailure());
    expect(f.source.requests, isEmpty);
  });

  test('busy guard and explicit revoke discard late vehicle success', () async {
    final f = _Fixture();
    final gate = Completer<Result<FuelVehicleResponse>>();
    f.source.onVehicle = (_) => gate.future;
    final pending = f.stage();
    expect(failure(await f.stage(id: 's2')), const InvalidOperationFailure());
    f.refresh.revoke();
    await f.source.signals.single.whenCancelled;
    gate.complete(Result.ok(v(f.source.requests.single)));
    expect(failure(await pending), const CancelledFailure());
    expect(failure(await f.stage()), const AuthorizationFailure());
    expect(f.source.requests, hasLength(1));
  });

  test('master reentry discards late error and prevents points request', () async {
    final f = _Fixture();
    final entered = Completer<void>();
    final gate = Completer<Result<FuelMasterResponse>>();
    f.source.onMaster = (_) {
      entered.complete();
      return gate.future;
    };
    final pending = f.stage();
    await entered.future;
    f.admission.activate(f.partition.workspace);
    var calls = 0;
    f.clock = () { calls++; return anchor; };
    gate.complete(const Result.error(AuthorizationFailure()));
    expect(failure(await pending), const CancelledFailure());
    expect(f.source.requests, hasLength(2));
    expect(f.source.signals.last.isCancelled, isTrue);
    expect(calls, 0);
  });

  test('dedicated points revoke discards late successful observation', () async {
    final f = _Fixture();
    final entered = Completer<void>();
    final gate = Completer<Result<FuelPointsResponse>>();
    f.source.onPoints = (_) {
      entered.complete();
      return gate.future;
    };
    final pending = f.stage();
    await entered.future;
    f.refresh.revoke();
    await f.source.signals.last.whenCancelled;
    gate.complete(Result.ok(p(f.source.requests.last)));
    expect(failure(await pending), const CancelledFailure());
  });

  test('typed failed completion advances high water and rollback takes precedence', () async {
    final f = _Fixture();
    f.clock = () => anchor.add(const Duration(seconds: 1));
    f.source.onVehicle = (_) {
      f.clock = () => anchor.add(const Duration(seconds: 3));
      return const Result.error(NetworkFailure());
    };
    expect(failure(await f.stage()), const NetworkFailure());
    f.clock = () => anchor.add(const Duration(seconds: 2));
    expect(failure(await f.stage()), const SecurityFailure());
    expect(f.source.requests, hasLength(1));
    final other = _Fixture();
    other.clock = () => anchor.add(const Duration(seconds: 1));
    other.source.onMaster = (_) {
      other.clock = () => anchor;
      return const Result.error(NetworkFailure());
    };
    expect(failure(await other.stage()), const SecurityFailure());
    other.clock = () => anchor.add(const Duration(seconds: 10));
    expect(failure(await other.stage()), const SecurityFailure());
    expect(other.source.requests, hasLength(2));
  });

  test('invalid clock and reentrant revoke prevent source calls', () async {
    final local = _Fixture();
    local.clock = () => anchor.toLocal();
    expect(failure(await local.stage()), const SecurityFailure());
    expect(local.source.requests, isEmpty);
    final revoked = _Fixture();
    revoked.clock = () {
      revoked.refresh.revoke();
      return anchor;
    };
    expect(failure(await revoked.stage()), const CancelledFailure());
    expect(revoked.source.requests, isEmpty);
  });

  test('current programming fault propagates and clears busy guard', () async {
    final f = _Fixture();
    f.source.onPoints = (_) => throw StateError('fabricated source bug');
    await expectLater(f.stage(), throwsStateError);
    f.source.onPoints = null;
    expect(await f.stage(id: 's2'), isA<Ok<FuelCandidateSnapshot>>());
  });
}
