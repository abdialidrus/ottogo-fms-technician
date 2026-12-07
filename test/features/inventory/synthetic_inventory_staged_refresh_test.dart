import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/workspace_admission.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_candidate_generation.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_candidate_rows.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_stage_pages.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/synthetic_inventory_staged_refresh.dart';

InventoryCandidatePartition scope({String epoch = 'epoch-a'}) {
  final binding = InventoryCandidatePartition.fixtureBinding;
  return InventoryCandidatePartition(binding: binding,
    workspace: WorkspaceIdentity(owner: binding.owner, organizationId: 'org-a',
      groupId: 'group-a', epoch: epoch));
}

InventoryVehicleRow vehicle(String id, {String org = 'org-a',
  List<String> groups = const ['group-a'], String? label}) =>
    InventoryVehicleRow(id: id, organizationId: org, groupIds: groups,
      active: false, meter: InventoryMeterReference(vehicleId: id),
      name: label, plateNumber: label, vin: label,
      gpsPlacement: label, fuelSource: label);

InventoryGpsGroup group({String id = 'group-a', String org = 'org-a', bool active = true}) =>
    InventoryGpsGroup(id: id, organizationId: org, active: active);

InventoryGpsObservation device(String id, {List<InventoryGpsGroup>? groups}) =>
    InventoryGpsObservation(id: id, active: false, groups: groups ?? [group()],
      externalId: '000Ab', simNumber: '001234');

InventoryVehiclePage vPage(InventoryPageRequest r, {
  int total = 0, int? page, int? limit, List<InventoryVehicleRow> rows = const [],
}) => InventoryVehiclePage(request: r, page: page ?? r.page,
    limit: limit ?? r.limit, total: total, rows: rows);

InventoryGpsPage gPage(InventoryPageRequest r, [List<InventoryGpsObservation> rows = const []]) =>
    InventoryGpsPage(request: r, rows: rows);

InventoryUnassignedResponse uPage(InventoryUnassignedRequest r,
    [List<InventoryUnassignedSummary> rows = const []]) =>
    InventoryUnassignedResponse(request: r, rows: rows);

InventoryUnassignedSummary summary(String id, {bool active = false,
  String external = '000Ab'}) => InventoryUnassignedSummary(
    id: id, active: active, externalId: external, simNumber: '001234',
  );

final class _Source implements SyntheticInventoryPageSource {
  final vehicleRequests = <InventoryPageRequest>[];
  final gpsRequests = <InventoryPageRequest>[];
  final summaryRequests = <InventoryUnassignedRequest>[];
  final signals = <InventoryStageCancellation>[];
  FutureOr<Result<InventoryVehiclePage>> Function(InventoryPageRequest)? onVehicle;
  FutureOr<Result<InventoryGpsPage>> Function(InventoryPageRequest)? onGps;
  FutureOr<Result<InventoryUnassignedResponse>> Function(InventoryUnassignedRequest)? onSummary;

  @override
  Future<Result<InventoryVehiclePage>> vehicles(
    InventoryPageRequest request, InventoryStageCancellation cancellation,
  ) async {
    vehicleRequests.add(request);
    signals.add(cancellation);
    return onVehicle == null ? Result.ok(vPage(request)) : await onVehicle!(request);
  }

  @override
  Future<Result<InventoryGpsPage>> devices(
    InventoryPageRequest request, InventoryStageCancellation cancellation,
  ) async {
    gpsRequests.add(request);
    signals.add(cancellation);
    return onGps == null ? Result.ok(gPage(request)) : await onGps!(request);
  }

  @override
  Future<Result<InventoryUnassignedResponse>> unassigned(
    InventoryUnassignedRequest request, InventoryStageCancellation cancellation,
  ) async {
    summaryRequests.add(request);
    signals.add(cancellation);
    return onSummary == null ? Result.ok(uPage(request)) : await onSummary!(request);
  }
}

final class _Fixture {
  _Fixture() {
    ticket = admission.activate(partition.workspace);
    refresh = SyntheticInventoryStagedRefresh(partition: partition,
      admission: admission, ticket: ticket, source: source,
      clock: () => clock?.call() ?? anchor.add(Duration(microseconds: ticks++)));
  }
  final partition = scope();
  final source = _Source();
  final admission = WorkspaceAdmission();
  final anchor = DateTime.utc(2026, 1, 1);
  late final WorkspaceTicket ticket;
  late final SyntheticInventoryStagedRefresh refresh;
  DateTime Function()? clock;
  int ticks = 0;

  InventoryGenerationIdentity identity(InventoryGenerationKind kind, {String id = 'g1'}) =>
      InventoryGenerationIdentity(partition: partition, kind: kind, generationId: id);
  Future<Result<InventoryCandidateGeneration>> v() =>
      refresh.stage(identity(InventoryGenerationKind.vehicle));
  Future<Result<InventoryCandidateGeneration>> g() =>
      refresh.stage(identity(InventoryGenerationKind.gps));
}

Failure failure(Result<InventoryCandidateGeneration> value) =>
    (value as Err<InventoryCandidateGeneration>).failure;

void main() {
  test('empty vehicle and GPS observations remain independent and distinct coverage', () async {
    final f = _Fixture();
    final v = (await f.v() as Ok<InventoryCandidateGeneration>).value as InventoryVehicleGeneration;
    expect(v.rows, isEmpty);
    expect(v.coverage, InventoryCoverage.completeObserved);
    expect(f.source.gpsRequests, isEmpty);
    expect(f.source.summaryRequests, isEmpty);
    final g = (await f.g() as Ok<InventoryCandidateGeneration>).value as InventoryGpsGeneration;
    expect(g.rows, isEmpty);
    expect(g.coverage, InventoryCoverage.unverified);
    expect(g.manifest.completenessVerified, isFalse);
    expect(g.manifest.pageCount, 1);
    expect(g.manifest.unassignedCount, 0);
    expect(f.source.summaryRequests, hasLength(1));
    expect(g.observedFrom.isAfter(v.observedThrough), isTrue);
  });

  test('vehicle nested clamp and exact final page preserve observed rows', () async {
    final f = _Fixture();
    f.source.onVehicle = (r) => Result.ok(vPage(r, total: 3, limit: 2,
      rows: r.page == 1 ? [vehicle('a'), vehicle('b')] : [vehicle('c')]));
    final v = (await f.v() as Ok<InventoryCandidateGeneration>).value as InventoryVehicleGeneration;
    expect(v.rows.map((r) => r.id), ['a', 'b', 'c']);
    expect(v.manifest.effectivePageSize, 2);
    expect(v.manifest.pageCount, 2);
    expect(f.source.vehicleRequests.map((r) => r.limit), [20, 2]);
    expect(f.source.summaryRequests, isEmpty);
  });

  test('vehicle invalid metadata and impossible total abort on first page', () async {
    for (final make in <InventoryVehiclePage Function(InventoryPageRequest)>[
      (r) => vPage(r, page: 2), (r) => vPage(r, limit: 21),
      (r) => vPage(r, limit: 0), (r) => vPage(r, total: -1),
    ]) {
      final f = _Fixture();
      f.source.onVehicle = (r) => Result.ok(make(r));
      expect(failure(await f.v()), const InvalidResponseFailure());
      expect(f.source.vehicleRequests, hasLength(1));
    }
    for (final total in [4001, 201]) {
      final f = _Fixture();
      f.source.onVehicle = (r) => Result.ok(vPage(r, total: total,
        limit: total == 201 ? 1 : 20));
      expect(failure(await f.v()), const InvalidOperationFailure());
      expect(f.source.vehicleRequests, hasLength(1));
    }
  });

  test('vehicle rejects unstable metadata duplicate IDs and short nonfinal page', () async {
    for (final make in <InventoryVehiclePage Function(InventoryPageRequest)>[
      (r) => vPage(r, total: 4, limit: 2, rows: [vehicle('c'), vehicle('d')]),
      (r) => vPage(r, total: 3, limit: 1, rows: [vehicle('c')]),
      (r) => vPage(r, total: 3, limit: 2, rows: [vehicle('a')]),
      (r) => vPage(r, total: 3, limit: 2, rows: []),
    ]) {
      final f = _Fixture();
      f.source.onVehicle = (r) => Result.ok(r.page == 1
        ? vPage(r, total: 3, limit: 2, rows: [vehicle('a'), vehicle('b')]) : make(r));
      expect(failure(await f.v()), const ConflictFailure());
      expect(f.source.vehicleRequests, hasLength(2));
    }
  });

  test('vehicle rejects foreign org or missing selected group before further fetch', () async {
    for (final row in [vehicle('a', org: 'org-b'), vehicle('a', groups: ['group-b'])]) {
      final f = _Fixture();
      f.source.onVehicle = (r) => Result.ok(vPage(r, total: 1, rows: [row]));
      expect(failure(await f.v()), const AuthorizationFailure());
      expect(f.source.vehicleRequests, hasLength(1));
    }
  });

  test('GPS short pages continue to terminal, then summary intersection only', () async {
    final f = _Fixture();
    f.source.onGps = (r) => Result.ok(gPage(r, switch (r.page) {
      1 => [device('a', groups: [group(id: 'other'), group()])],
      2 => [device('b')],
      _ => [],
    }));
    f.source.onSummary = (r) => Result.ok(uPage(r, [summary('foreign'), summary('a')]));
    final g = (await f.g() as Ok<InventoryCandidateGeneration>).value as InventoryGpsGeneration;
    expect(g.rows.map((r) => r.id), ['a', 'b']);
    expect(g.rows.first.group.id, 'group-a');
    expect(g.rows.first.simNumber, '001234');
    expect(g.unassigned.map((r) => r.deviceId), ['a']);
    expect(g.manifest.pageCount, 3);
    expect(g.manifest.coverage, InventoryCoverage.unverified);
    expect(g.manifest.unassignedInterval.from.isAfter(g.manifest.listInterval.through), isTrue);
    expect(f.source.gpsRequests.map((r) => r.page), [1, 2, 3]);
    expect(f.source.gpsRequests.map((r) => r.limit), everyElement(10));
    expect(f.source.vehicleRequests, isEmpty);
  });

  test('GPS duplicate or contradictory raw groups rejected before minimization', () async {
    for (final groups in <List<InventoryGpsGroup>>[
      [group(), group()], [group(), group(active: false)],
    ]) {
      final f = _Fixture();
      f.source.onGps = (r) => Result.ok(gPage(r, [device('a', groups: groups)]));
      expect(failure(await f.g()), const ConflictFailure());
      expect(f.source.summaryRequests, isEmpty);
    }
  });

  test('GPS missing inactive or cross-org group evidence denied', () async {
    for (final groups in <List<InventoryGpsGroup>>[
      [], [group(id: 'other')], [group(active: false)],
      [group(org: 'org-b')], [group(), group(id: 'other', org: 'org-b')],
    ]) {
      final f = _Fixture();
      f.source.onGps = (r) => Result.ok(gPage(r, [device('a', groups: groups)]));
      expect(failure(await f.g()), const AuthorizationFailure());
      expect(f.source.summaryRequests, isEmpty);
    }
  });

  test('GPS repeat ID rejected without unassigned request', () async {
    final f = _Fixture();
    f.source.onGps = (r) => Result.ok(gPage(r, [device('a')]));
    expect(failure(await f.g()), const ConflictFailure());
    expect(f.source.gpsRequests, hasLength(2));
    expect(f.source.summaryRequests, isEmpty);
  });

  test('GPS 1990 records plus terminal allowed, nonempty final page rejected', () async {
    for (final terminal in [true, false]) {
      final f = _Fixture();
      f.source.onGps = (r) => Result.ok(gPage(r,
        r.page == 200 && terminal ? [] :
          List.generate(10, (i) => device('d-${r.page}-$i'))));
      final result = await f.g();
      expect(f.source.gpsRequests, hasLength(200));
      if (terminal) {
        final g = (result as Ok<InventoryCandidateGeneration>).value as InventoryGpsGeneration;
        expect(g.rows, hasLength(1990));
        expect(g.manifest.pageCount, 200);
        expect(f.source.summaryRequests, hasLength(1));
      } else {
        expect(failure(result), const InvalidOperationFailure());
        expect(f.source.summaryRequests, isEmpty);
      }
    }
  });

  test('GPS unassigned conflict and duplicate foreign summary rejected', () async {
    for (final rows in <List<InventoryUnassignedSummary>>[
      [summary('a', active: true)], [summary('a', external: '000AB')],
      [summary('foreign'), summary('foreign')],
    ]) {
      final f = _Fixture();
      f.source.onGps = (r) => Result.ok(gPage(r, r.page == 1 ? [device('a')] : []));
      f.source.onSummary = (r) => Result.ok(uPage(r, rows));
      expect(failure(await f.g()), const ConflictFailure());
      expect(f.source.summaryRequests, hasLength(1));
    }
  });

  test('unassigned failure is not observed empty and no retry occurs', () async {
    final f = _Fixture();
    final limited = RateLimitFailure(retryAfter: const Duration(seconds: 60));
    f.source.onSummary = (_) => Result.error(limited);
    expect(failure(await f.g()), limited);
    expect(f.source.gpsRequests, hasLength(1));
    expect(f.source.summaryRequests, hasLength(1));
  });

  test('bounded response constructors reject oversize lists before copying all', () async {
    final f = _Fixture();
    f.source.onVehicle = (r) => Result.ok(vPage(r, total: 21,
      rows: List.generate(21, (i) => vehicle('v-$i'))));
    expect(failure(await f.v()), const InvalidResponseFailure());
    f.source.onGps = (r) => Result.ok(gPage(r, List.generate(11, (i) => device('d-$i'))));
    expect(failure(await f.g()), const InvalidResponseFailure());
    expect(() => device('a', groups: List.generate(129, (i) => group(id: 'g-$i'))),
        throwsArgumentError);
    final request = InventoryUnassignedRequest(f.identity(InventoryGenerationKind.gps));
    expect(() => InventoryUnassignedResponse(request: request,
      rows: Iterable.generate(10001, (i) => summary('d-$i'))), throwsArgumentError);
    final large = InventoryUnassignedSummary(id: 'large', active: true,
      externalId: 'x' * 1024, simNumber: 'x' * 1024,
      model: 'x' * 1024, protocol: 'x' * 1024);
    expect(() => InventoryUnassignedResponse(request: request,
      rows: Iterable.generate(3000, (_) => large)), throwsArgumentError);
  });

  test('vehicle logical budget enforced before traversal finishes', () async {
    final f = _Fixture();
    f.source.onVehicle = (r) => Result.ok(vPage(r, total: 2000,
      rows: List.generate(20, (i) => vehicle('v-${r.page}-$i', label: 'x' * 1024))));
    expect(failure(await f.v()), const InvalidOperationFailure());
    expect(f.source.vehicleRequests.length, lessThan(100));
  });

  test('request replay rejected for vehicle GPS and unassigned response', () async {
    final f = _Fixture();
    expect(await f.v(), isA<Ok<InventoryCandidateGeneration>>());
    final oldVehicle = f.source.vehicleRequests.single;
    f.source.onVehicle = (_) => Result.ok(vPage(oldVehicle));
    expect(failure(await f.v()), const InvalidResponseFailure());
    expect(await f.g(), isA<Ok<InventoryCandidateGeneration>>());
    final oldGps = f.source.gpsRequests.single;
    final oldSummary = f.source.summaryRequests.single;
    f.source.onGps = (_) => Result.ok(gPage(oldGps));
    expect(failure(await f.g()), const InvalidResponseFailure());
    f.source.onGps = null;
    f.source.onSummary = (_) => Result.ok(uPage(oldSummary));
    expect(failure(await f.g()), const InvalidResponseFailure());
  });

  test('foreign epoch and stale ticket deny without source calls', () async {
    final f = _Fixture();
    final other = InventoryGenerationIdentity(partition: scope(epoch: 'epoch-b'),
      kind: InventoryGenerationKind.vehicle, generationId: 'g1');
    expect(failure(await f.refresh.stage(other)), const AuthorizationFailure());
    f.admission.activate(f.partition.workspace);
    expect(failure(await f.g()), const AuthorizationFailure());
    expect(f.source.signals, isEmpty);
  });

  test('pending vehicle stage excludes GPS and explicit revoke discards late success', () async {
    final f = _Fixture();
    final gate = Completer<Result<InventoryVehiclePage>>();
    f.source.onVehicle = (_) => gate.future;
    final pending = f.v();
    expect(failure(await f.g()), const InvalidOperationFailure());
    f.refresh.revoke();
    await f.source.signals.single.whenCancelled;
    gate.complete(Result.ok(vPage(f.source.vehicleRequests.single)));
    expect(failure(await pending), const CancelledFailure());
    expect(failure(await f.g()), const AuthorizationFailure());
  });

  test('same workspace reentry discards pending unassigned response', () async {
    final f = _Fixture();
    final entered = Completer<void>();
    final gate = Completer<Result<InventoryUnassignedResponse>>();
    f.source.onSummary = (_) {
      entered.complete();
      return gate.future;
    };
    final pending = f.g();
    await entered.future;
    f.admission.activate(f.partition.workspace);
    gate.complete(Result.ok(uPage(f.source.summaryRequests.single)));
    expect(failure(await pending), const CancelledFailure());
    expect(f.source.signals.last.isCancelled, isTrue);
  });

  test('shared clock high water rejects rollback across vehicle and GPS stages', () async {
    final f = _Fixture();
    expect(await f.v(), isA<Ok<InventoryCandidateGeneration>>());
    f.clock = () => f.anchor;
    expect(failure(await f.g()), const SecurityFailure());
    expect(f.source.gpsRequests, isEmpty);
    f.clock = () => f.anchor.add(const Duration(days: 1));
    expect(failure(await f.g()), const SecurityFailure());
  });

  test('local clock and reentrant revoke fail before source invocation', () async {
    final local = _Fixture();
    local.clock = () => local.anchor.toLocal();
    expect(failure(await local.v()), const SecurityFailure());
    expect(local.source.signals, isEmpty);
    final revoked = _Fixture();
    revoked.clock = () {
      revoked.refresh.revoke();
      return revoked.anchor;
    };
    expect(failure(await revoked.g()), const CancelledFailure());
    expect(revoked.source.signals, isEmpty);
  });

  test('current programming error remains observable and releases stage busy guard', () async {
    final f = _Fixture();
    f.source.onVehicle = (_) => throw StateError('fixture bug');
    await expectLater(f.v(), throwsStateError);
    f.source.onVehicle = null;
    expect(await f.g(), isA<Ok<InventoryCandidateGeneration>>());
  });

  test('typed failure advances high water without producing a generation', () async {
    final f = _Fixture();
    f.clock = () => f.anchor.add(const Duration(seconds: 1));
    f.source.onVehicle = (_) {
      f.clock = () => f.anchor.add(const Duration(seconds: 3));
      return const Result.error(NetworkFailure());
    };
    expect(failure(await f.v()), const NetworkFailure());
    f.clock = () => f.anchor.add(const Duration(seconds: 2));
    expect(failure(await f.g()), const SecurityFailure());
    expect(f.source.gpsRequests, isEmpty);
  });

  test('rollback at typed failed completion supersedes failure', () async {
    final f = _Fixture();
    f.clock = () => f.anchor.add(const Duration(seconds: 1));
    f.source.onVehicle = (_) {
      f.clock = () => f.anchor;
      return const Result.error(NetworkFailure());
    };
    expect(failure(await f.v()), const SecurityFailure());
    f.clock = () => f.anchor.add(const Duration(seconds: 2));
    expect(failure(await f.g()), const SecurityFailure());
    expect(f.source.gpsRequests, isEmpty);
  });

  test('revoked typed failed completion does not invoke clock again', () async {
    final f = _Fixture();
    final gate = Completer<Result<InventoryVehiclePage>>();
    f.source.onVehicle = (_) => gate.future;
    final pending = f.v();
    f.refresh.revoke();
    var calls = 0;
    f.clock = () {
      calls++;
      return f.anchor;
    };
    gate.complete(const Result.error(AuthorizationFailure()));
    expect(failure(await pending), const CancelledFailure());
    expect(calls, 0);
  });
}
