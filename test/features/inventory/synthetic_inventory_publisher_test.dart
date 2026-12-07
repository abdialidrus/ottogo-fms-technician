import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/workspace_admission.dart';
import 'package:ottogo_fms_technician/features/inventory/data/synthetic_inventory_publisher.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_candidate_generation.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_candidate_ports.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_candidate_rows.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_stage_pages.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_local_resolution.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_assignment_evidence.dart';

const vehicleKind = InventoryGenerationKind.vehicle;
const gpsKind = InventoryGenerationKind.gps;

InventoryCandidatePartition scope({String epoch = 'epoch-a'}) {
  final binding = InventoryCandidatePartition.fixtureBinding;
  return InventoryCandidatePartition(binding: binding,
    workspace: WorkspaceIdentity(owner: binding.owner, organizationId: 'org-a',
      groupId: 'group-a', epoch: epoch));
}

final anchor = DateTime.utc(2026, 1, 1, 0, 0, 0, 0, 123);

InventoryVehicleRow vehicleRow({String id = 'v1', String? plate = 'B 1234 XYZ', String? deviceId = 'd1',
  String? linkedExternal = '000Ab'}) => InventoryVehicleRow(
  id: id, organizationId: 'org-a', groupIds: ['other', 'group-a'],
  active: false, plateNumber: plate, name: '', vin: '000V',
  type: InventoryLabelReference(id: 'type-a'),
  model: InventoryLabelReference(id: 'model-a', label: ''),
  device: deviceId == null ? null : InventoryDeviceLink(id: deviceId, externalId: linkedExternal),
  gpsPlacement: 'fixture', fuelSource: 'fixture-other',
  createdAt: anchor, updatedAt: anchor,
  meter: InventoryMeterReference(vehicleId: id, hourMeter: -1.25,
    hourMeterUpdatedAt: anchor, currentOdometerKm: 0, hourMeterBase: 1,
    deviceDistanceBaseKm: 1.5, odometerSource: '', updatedAt: anchor),
);

InventoryGpsObservation gpsRow({String id = 'd1', String? external = '000Ab'}) => InventoryGpsObservation(
  id: id, active: false,
  groups: [InventoryGpsGroup(id: 'group-a', organizationId: 'org-a', active: true)],
  externalId: external, dataSourceId: 'source-a', simNumber: '001234',
  model: '', protocol: 'fixture', isPlugAndPlay: false, createdAt: anchor,
);

final class _Source implements SyntheticInventoryPageSource {
  final vehicleRequests = <InventoryPageRequest>[];
  final gpsRequests = <InventoryPageRequest>[];
  final summaryRequests = <InventoryUnassignedRequest>[];
  final signals = <InventoryStageCancellation>[];
  FutureOr<Result<InventoryVehiclePage>> Function(InventoryPageRequest)? onVehicle;
  FutureOr<Result<InventoryUnassignedResponse>> Function(InventoryUnassignedRequest)? onSummary;
  FutureOr<Result<InventoryGpsPage>> Function(InventoryPageRequest)? onGps;
  bool empty = false;

  InventoryVehiclePage vehiclePage(InventoryPageRequest r) => InventoryVehiclePage(
    request: r, page: r.page, limit: r.limit, total: empty ? 0 : 1,
    rows: empty ? [] : [vehicleRow()]);

  @override
  Future<Result<InventoryVehiclePage>> vehicles(
    InventoryPageRequest request, InventoryStageCancellation cancellation,
  ) async {
    vehicleRequests.add(request);
    signals.add(cancellation);
    return onVehicle == null ? Result.ok(vehiclePage(request)) : await onVehicle!(request);
  }

  @override
  Future<Result<InventoryGpsPage>> devices(
    InventoryPageRequest request, InventoryStageCancellation cancellation,
  ) async {
    gpsRequests.add(request);
    signals.add(cancellation);
    if (onGps != null) return await onGps!(request);
    return Result.ok(InventoryGpsPage(request: request,
      rows: empty || request.page != 1 ? [] : [gpsRow()]));
  }

  @override
  Future<Result<InventoryUnassignedResponse>> unassigned(
    InventoryUnassignedRequest request, InventoryStageCancellation cancellation,
  ) async {
    summaryRequests.add(request);
    signals.add(cancellation);
    return onSummary == null ? Result.ok(InventoryUnassignedResponse(request: request,
      rows: empty ? [] : [InventoryUnassignedSummary(id: 'd1', active: false,
        externalId: '000Ab', simNumber: '001234')])) : await onSummary!(request);
  }
}

final class _Fixture {
  _Fixture({Future<void> Function()? beforePointer, Future<void> Function()? afterCommit,
    Future<void> Function()? beforeReadReturn,
    Duration? vehicleAge = const Duration(minutes: 5),
    Duration? gpsAge = const Duration(minutes: 5)}) {
    publisher = SyntheticInventoryPublisher(source: source,
      clock: () => clock?.call() ?? anchor.add(Duration(microseconds: ticks++)),
      beforePointerForTest: beforePointer, afterCommitForTest: afterCommit,
      beforeReadReturnForTest: beforeReadReturn,
      vehicleFixtureMaximumAge: vehicleAge, gpsFixtureMaximumAge: gpsAge);
    ticket = publisher.activate(partition)!;
    addTearDown(publisher.drainAndClose);
  }
  final source = _Source();
  final partition = scope();
  late final SyntheticInventoryPublisher publisher;
  late WorkspaceTicket ticket;
  DateTime Function()? clock;
  int ticks = 0;
  InventoryGenerationIdentity id(InventoryGenerationKind kind, String id,
      {InventoryCandidatePartition? selected}) =>
    InventoryGenerationIdentity(partition: selected ?? partition, kind: kind, generationId: id);
  Future<Result<InventoryPublicationOutcome>> run(InventoryGenerationKind kind, String next,
      {String? previous}) => publisher.refreshAndPublish(ticket,
        InventoryPublicationRequest(next: id(kind, next),
          expectedPrevious: previous == null ? null : id(kind, previous)));
  Future<InventoryPublicationOutcome> publish(InventoryGenerationKind kind, String next,
      {String? previous}) async =>
    (await run(kind, next, previous: previous) as Ok<InventoryPublicationOutcome>).value;
  Future<InventoryPublicationAudit> audit(InventoryGenerationKind kind) =>
    publisher.auditForTest(partition, kind);
  Future<Result<InventoryCacheReceipt?>> read(InventoryGenerationKind kind) =>
    publisher.readActive(ticket, partition, kind);
  Future<InventoryCacheReceipt> receipt(InventoryGenerationKind kind) async =>
    (await read(kind) as Ok<InventoryCacheReceipt?>).value!;
  InventoryLookupResult lookup(InventoryCacheReceipt receipt, InventoryIdentifierKind kind,
      Iterable<String?> values) => publisher.lookup(ticket, receipt, kind, values);
  InventorySelection select(InventoryLookupResult result, String id) =>
    publisher.select(ticket, result, id);
  Future<Result<InventoryPairReceipt>> readPair() => publisher.readPair(ticket, partition);
  Future<InventoryPairReceipt> pair() async => (await readPair() as Ok<InventoryPairReceipt>).value;
  InventoryAssignmentProjection observe(InventoryPairReceipt pair, String id) =>
    publisher.observeAssignment(ticket, pair, id);
  Future<void> publishBoth() async {
    expect(await publish(vehicleKind, 'v-gen'), InventoryPublicationOutcome.committedCurrent);
    expect(await publish(gpsKind, 'g-gen'), InventoryPublicationOutcome.committedCurrent);
  }
}

void main() {
  test('independent first publications retain both pointers and typed evidence counts', () async {
    final f = _Fixture();
    expect(await f.publish(vehicleKind, 'g1'), InventoryPublicationOutcome.committedCurrent);
    expect((await f.audit(gpsKind)).activeGeneration, isNull);
    expect(await f.publish(gpsKind, 'g1'), InventoryPublicationOutcome.committedCurrent);
    final v = await f.audit(vehicleKind);
    final g = await f.audit(gpsKind);
    expect(v.activeGeneration, 'g1');
    expect(g.activeGeneration, 'g1');
    expect(v.recordCount, 1);
    expect(v.evidenceCount, 2);
    expect(g.recordCount, 1);
    expect(g.evidenceCount, 1);
    expect(f.source.summaryRequests, hasLength(1));
  });

  test('observed empty generations publish independently', () async {
    final f = _Fixture();
    f.source.empty = true;
    for (final kind in [vehicleKind, gpsKind]) {
      expect(await f.publish(kind, 'g1'), InventoryPublicationOutcome.committedCurrent);
      final audit = await f.audit(kind);
      expect(audit.activeGeneration, 'g1');
      expect(audit.generationCount, 1);
      expect(audit.recordCount, 0);
      expect(audit.evidenceCount, 0);
    }
  });

  test('CAS preserves old generation and other kind pointer', () async {
    final f = _Fixture();
    await f.publish(vehicleKind, 'g1');
    await f.publish(gpsKind, 'g1');
    expect(await f.publish(vehicleKind, 'g2', previous: 'g1'), InventoryPublicationOutcome.committedCurrent);
    final v = await f.audit(vehicleKind);
    final g = await f.audit(gpsKind);
    expect(v.activeGeneration, 'g2');
    expect(v.generationCount, 2);
    expect(v.evidenceCount, 4);
    expect(g.activeGeneration, 'g1');
    expect(g.generationCount, 1);
  });

  test('stale expected previous and retired ID cannot replace generation', () async {
    final f = _Fixture();
    await f.publish(gpsKind, 'g1');
    await f.publish(gpsKind, 'g2', previous: 'g1');
    expect(await f.publish(gpsKind, 'g3'), InventoryPublicationOutcome.previousMismatch);
    expect(await f.publish(gpsKind, 'g3', previous: 'g1'), InventoryPublicationOutcome.previousMismatch);
    expect(await f.publish(gpsKind, 'g1', previous: 'g2'), InventoryPublicationOutcome.previousMismatch);
    expect((await f.audit(gpsKind)).activeGeneration, 'g2');
    expect((await f.audit(gpsKind)).generationCount, 2);
    expect(f.publisher.reviewRequired, isFalse);
  });

  test('foreign epoch and superseded ticket denied before source', () async {
    final f = _Fixture();
    final other = scope(epoch: 'epoch-b');
    final request = InventoryPublicationRequest(
      next: f.id(vehicleKind, 'g1', selected: other), expectedPrevious: null);
    expect((await f.publisher.refreshAndPublish(f.ticket, request)
        as Ok<InventoryPublicationOutcome>).value, InventoryPublicationOutcome.denied);
    final replacement = f.publisher.activate(f.partition)!;
    expect(await f.publish(vehicleKind, 'g1'), InventoryPublicationOutcome.denied);
    expect(f.source.vehicleRequests, isEmpty);
    f.ticket = replacement;
    expect(await f.publish(vehicleKind, 'g1'), InventoryPublicationOutcome.committedCurrent);
  });

  test('failed unassigned observation preserves both kinds without retry', () async {
    final f = _Fixture();
    await f.publish(vehicleKind, 'g1');
    await f.publish(gpsKind, 'g1');
    f.source.onSummary = (_) => const Result.error(NetworkFailure());
    expect((await f.run(gpsKind, 'g2', previous: 'g1')
        as Err<InventoryPublicationOutcome>).failure, const NetworkFailure());
    expect((await f.audit(vehicleKind)).activeGeneration, 'g1');
    expect((await f.audit(gpsKind)).activeGeneration, 'g1');
    expect(f.source.summaryRequests, hasLength(2));
    expect(f.publisher.admissionFaulted, isFalse);
  });

  test('current authorization fault blocks both kinds and preserves data', () async {
    final f = _Fixture();
    await f.publish(vehicleKind, 'g1');
    await f.publish(gpsKind, 'g1');
    f.source.onSummary = (_) => const Result.error(AuthorizationFailure());
    expect((await f.run(gpsKind, 'g2', previous: 'g1')
        as Err<InventoryPublicationOutcome>).failure, const AuthorizationFailure());
    expect(f.publisher.admissionFaulted, isTrue);
    expect(f.publisher.reviewRequired, isFalse);
    expect(f.publisher.activate(f.partition), isNull);
    expect(await f.publish(vehicleKind, 'g2', previous: 'g1'), InventoryPublicationOutcome.denied);
    expect((await f.audit(vehicleKind)).activeGeneration, 'g1');
    expect((await f.audit(gpsKind)).activeGeneration, 'g1');
  });

  test('shared owner clock rollback across kinds blocks before fetch', () async {
    final f = _Fixture();
    await f.publish(vehicleKind, 'g1');
    f.clock = () => anchor;
    expect((await f.run(gpsKind, 'g1') as Err<InventoryPublicationOutcome>).failure,
        const SecurityFailure());
    expect(f.source.gpsRequests, isEmpty);
    expect(f.publisher.admissionFaulted, isTrue);
  });

  test('pending stage denies concurrent kind and drain waits for actual settlement', () async {
    final f = _Fixture();
    final gate = Completer<Result<InventoryVehiclePage>>();
    f.source.onVehicle = (_) => gate.future;
    final pending = f.publish(vehicleKind, 'g1');
    expect(await f.publish(gpsKind, 'g1'), InventoryPublicationOutcome.busy);
    expect(f.publisher.activate(f.partition), isNull);
    await expectLater(f.audit(vehicleKind), throwsStateError);
    final closing = f.publisher.drainAndClose();
    expect(identical(closing, f.publisher.drainAndClose()), isTrue);
    var closed = false;
    unawaited(closing.then((_) { closed = true; }));
    await f.source.signals.single.whenCancelled;
    expect(closed, isFalse);
    gate.complete(Result.ok(f.source.vehiclePage(f.source.vehicleRequests.single)));
    expect(await pending, InventoryPublicationOutcome.denied);
    expect(await closing, InventoryFixtureCloseOutcome.closed);
  });

  test('prepointer failure rolls back candidate and latches review', () async {
    var fail = false;
    final f = _Fixture(beforePointer: () async {
      if (fail) throw StateError('fixture prepointer fault');
    });
    await f.publish(vehicleKind, 'g1');
    await f.publish(gpsKind, 'g1');
    fail = true;
    expect(await f.publish(vehicleKind, 'g2', previous: 'g1'), InventoryPublicationOutcome.requiresReview);
    expect((await f.audit(vehicleKind)).generationCount, 1);
    expect((await f.audit(vehicleKind)).activeGeneration, 'g1');
    expect((await f.audit(gpsKind)).activeGeneration, 'g1');
    expect(f.publisher.reviewRequired, isTrue);
    expect(f.publisher.activate(f.partition), isNull);
  });

  test('revocation at prepointer barrier aborts and requires review', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final f = _Fixture(beforePointer: () async {
      entered.complete();
      await release.future;
    });
    final pending = f.publish(gpsKind, 'g1');
    await entered.future;
    f.publisher.revoke();
    release.complete();
    expect(await pending, InventoryPublicationOutcome.requiresReview);
    expect((await f.audit(gpsKind)).generationCount, 0);
    expect((await f.audit(gpsKind)).activeGeneration, isNull);
  });

  test('acknowledged commit hidden after revoke, no review required', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final f = _Fixture(afterCommit: () async {
      entered.complete();
      await release.future;
    });
    final pending = f.publish(gpsKind, 'g1');
    await entered.future;
    f.publisher.revoke();
    release.complete();
    expect(await pending, InventoryPublicationOutcome.committedHidden);
    expect((await f.audit(gpsKind)).activeGeneration, 'g1');
    expect(f.publisher.reviewRequired, isFalse);
  });

  test('postcommit failure retains acknowledged generation and blocks owner', () async {
    final f = _Fixture(afterCommit: () async => throw StateError('fixture postcommit fault'));
    expect(await f.publish(vehicleKind, 'g1'), InventoryPublicationOutcome.requiresReview);
    expect((await f.audit(vehicleKind)).activeGeneration, 'g1');
    expect(f.publisher.reviewRequired, isTrue);
    expect(await f.publisher.drainAndClose(), InventoryFixtureCloseOutcome.closedRequiresReview);
  });

  test('unexpected current adapter error propagates and blocks admission', () async {
    final f = _Fixture();
    await f.publish(vehicleKind, 'g1');
    f.source.onVehicle = (_) => throw StateError('fixture adapter bug');
    await expectLater(f.run(vehicleKind, 'g2', previous: 'g1'), throwsStateError);
    expect(f.publisher.admissionFaulted, isTrue);
    expect(f.publisher.reviewRequired, isFalse);
    expect((await f.audit(vehicleKind)).activeGeneration, 'g1');
  });

  test('confirmed absence differs from observed empty for both inventory kinds', () async {
    final f = _Fixture();
    expect((await f.read(vehicleKind) as Ok<InventoryCacheReceipt?>).value, isNull);
    f.source.empty = true;
    await f.publish(vehicleKind, 'g1');
    final vehicle = await f.receipt(vehicleKind);
    expect(vehicle.isEmpty, isTrue);
    expect(vehicle.coverage, InventoryCoverage.completeObserved);
    expect(f.lookup(vehicle, InventoryIdentifierKind.vehicleId, ['v1']).status,
        InventoryLookupStatus.noObservedMatch);
    expect((await f.read(gpsKind) as Ok<InventoryCacheReceipt?>).value, isNull);
    await f.publish(gpsKind, 'g1');
    final gps = await f.receipt(gpsKind);
    expect(gps.isEmpty, isTrue);
    final result = f.lookup(gps, InventoryIdentifierKind.deviceId, ['d1']);
    expect(result.coverage, InventoryCoverage.unverified);
    expect(result.status, InventoryLookupStatus.noObservedMatch);
  });

  test('plate trim and uppercase only with explicit exact record selection', () async {
    final f = _Fixture();
    await f.publish(vehicleKind, 'g1');
    final receipt = await f.receipt(vehicleKind);
    expect(f.lookup(receipt, InventoryIdentifierKind.plateNumber, ['B 1234']).status,
        InventoryLookupStatus.noObservedMatch);
    expect(f.lookup(receipt, InventoryIdentifierKind.plateNumber, ['B1234XYZ']).status,
        InventoryLookupStatus.noObservedMatch);
    final result = f.lookup(receipt, InventoryIdentifierKind.plateNumber,
        [' b 1234 xyz ', 'B 1234 XYZ']);
    expect(result.status, InventoryLookupStatus.uniqueCandidate);
    expect(result.matches.single.identifier, 'B 1234 XYZ');
    expect(result.matches.single.active, isFalse);
    expect(result.identity, receipt.identity);
    expect(() => result.matches.clear(), throwsUnsupportedError);
    final selection = f.select(result, 'v1');
    expect(selection.status, InventorySelectionStatus.selectedCandidate);
    expect(selection.match!.active, isFalse);
    expect(f.select(result, 'v1').status, InventorySelectionStatus.denied);
  });

  test('GPS external ID preserves case and leading zeros, no cross-namespace matching', () async {
    final f = _Fixture();
    await f.publish(gpsKind, 'g1');
    final receipt = await f.receipt(gpsKind);
    expect(f.lookup(receipt, InventoryIdentifierKind.externalId, ['000AB']).status,
        InventoryLookupStatus.noObservedMatch);
    expect(f.lookup(receipt, InventoryIdentifierKind.externalId, ['Ab']).status,
        InventoryLookupStatus.noObservedMatch);
    expect(f.lookup(receipt, InventoryIdentifierKind.deviceId, ['000Ab']).status,
        InventoryLookupStatus.noObservedMatch);
    expect(f.lookup(receipt, InventoryIdentifierKind.vehicleId, ['d1']).status,
        InventoryLookupStatus.denied);
    expect(f.lookup(receipt, InventoryIdentifierKind.externalId, [' 000Ab ']).status,
        InventoryLookupStatus.uniqueCandidate);
    expect(f.lookup(receipt, InventoryIdentifierKind.deviceId, ['D1']).status,
        InventoryLookupStatus.noObservedMatch);
    expect(f.lookup(receipt, InventoryIdentifierKind.deviceId, [' d1 ']).status,
        InventoryLookupStatus.invalidInput);
    expect(f.lookup(receipt, InventoryIdentifierKind.deviceId, ['d1']).status,
        InventoryLookupStatus.uniqueCandidate);
  });

  test('duplicate normalized plates return all exact candidates and never select first', () async {
    final f = _Fixture();
    f.source.onVehicle = (r) => Result.ok(InventoryVehiclePage(request: r,
      page: r.page, limit: r.limit, total: 2, rows: [
        vehicleRow(id: 'v2', plate: 'b 1234 xyz'),
        vehicleRow(id: 'v1'),
      ]));
    await f.publish(vehicleKind, 'g1');
    final receipt = await f.receipt(vehicleKind);
    final result = f.lookup(receipt, InventoryIdentifierKind.plateNumber, ['B 1234 XYZ']);
    expect(result.status, InventoryLookupStatus.ambiguousCandidates);
    expect(result.matches.map((r) => r.recordId), ['v1', 'v2']);
    expect(f.select(result, 'other').status, InventorySelectionStatus.invalidSelection);
    final again = f.lookup(receipt, InventoryIdentifierKind.plateNumber, ['B 1234 XYZ']);
    expect(f.select(again, 'v2').match!.recordId, 'v2');
  });

  test('GPS alternate collisions remain ambiguous with unverified coverage', () async {
    final f = _Fixture();
    f.source.onGps = (r) => Result.ok(InventoryGpsPage(request: r,
      rows: r.page == 1 ? [gpsRow(), gpsRow(id: 'd2')] : []));
    await f.publish(gpsKind, 'g1');
    final receipt = await f.receipt(gpsKind);
    final result = f.lookup(receipt, InventoryIdentifierKind.externalId, ['000Ab']);
    expect(result.coverage, InventoryCoverage.unverified);
    expect(result.status, InventoryLookupStatus.ambiguousCandidates);
    expect(result.matches.map((r) => r.recordId), ['d1', 'd2']);
    expect(f.select(result, 'd2').status, InventorySelectionStatus.selectedCandidate);
  });

  test('capture policy rejects structured, malformed, oversized and multiple capture', () async {
    final f = _Fixture();
    await f.publish(gpsKind, 'g1');
    final receipt = await f.receipt(gpsKind);
    for (final raw in ['https://fixture.invalid/d1', 'otg:d1', '//fixture.invalid/d1',
        '{"id":"d1"}', '[1]', '000Ab\n', String.fromCharCode(0xd800), 'x' * 1025]) {
      final result = f.lookup(receipt, InventoryIdentifierKind.externalId, ['000Ab', raw]);
      expect(result.status, InventoryLookupStatus.invalidInput);
      expect(result.matches, isEmpty);
    }
    expect(f.lookup(receipt, InventoryIdentifierKind.externalId, List.filled(17, '000Ab')).status,
        InventoryLookupStatus.invalidInput);
    expect(f.lookup(receipt, InventoryIdentifierKind.externalId, [null, '']).status,
        InventoryLookupStatus.emptyCapture);
    expect(f.lookup(receipt, InventoryIdentifierKind.externalId, ['000Ab', '000AB']).status,
        InventoryLookupStatus.ambiguousCapture);
    expect(f.lookup(receipt, InventoryIdentifierKind.externalId, ['000Ab', ' 000Ab ']).status,
        InventoryLookupStatus.uniqueCandidate);
    expect(f.source.gpsRequests, hasLength(2));
  });

  test('freshness is explicit per kind and stale at oldest-observation boundary', () async {
    final f = _Fixture(vehicleAge: const Duration(seconds: 5), gpsAge: null);
    await f.publish(vehicleKind, 'g1');
    await f.publish(gpsKind, 'g1');
    final gps = await f.receipt(gpsKind);
    final unknown = f.lookup(gps, InventoryIdentifierKind.deviceId, ['d1']);
    expect(unknown.status, InventoryLookupStatus.unknownFreshness);
    expect(unknown.matches, isEmpty);
    final v = await f.receipt(vehicleKind);
    f.clock = () => v.observedFrom.add(const Duration(seconds: 5, microseconds: -1));
    expect(f.lookup(v, InventoryIdentifierKind.vehicleId, ['v1']).status,
        InventoryLookupStatus.uniqueCandidate);
    f.clock = () => v.observedFrom.add(const Duration(seconds: 5));
    final stale = f.lookup(v, InventoryIdentifierKind.vehicleId, ['v1']);
    expect(stale.status, InventoryLookupStatus.stale);
    expect(stale.matches, isEmpty);
  });

  test('selection rechecks age rather than trusting prior fresh match', () async {
    final f = _Fixture(vehicleAge: const Duration(seconds: 5));
    await f.publish(vehicleKind, 'g1');
    final v = await f.receipt(vehicleKind);
    final result = f.lookup(v, InventoryIdentifierKind.vehicleId, ['v1']);
    f.clock = () => v.observedFrom.add(const Duration(seconds: 5));
    final selection = f.select(result, 'v1');
    expect(selection.status, InventorySelectionStatus.stale);
    expect(selection.match, isNull);
  });

  test('clock rollback at lookup or selection latches uncertainty across reads', () async {
    final f = _Fixture();
    await f.publish(gpsKind, 'g1');
    final g = await f.receipt(gpsKind);
    final match = f.lookup(g, InventoryIdentifierKind.deviceId, ['d1']);
    f.clock = () => anchor;
    expect(f.select(match, 'd1').status, InventorySelectionStatus.unknownFreshness);
    f.clock = () => anchor.add(const Duration(seconds: 1));
    final next = await f.receipt(gpsKind);
    expect(f.lookup(next, InventoryIdentifierKind.deviceId, ['d1']).status,
        InventoryLookupStatus.unknownFreshness);
    expect((await f.run(vehicleKind, 'g1') as Err<InventoryPublicationOutcome>).failure,
        const SecurityFailure());
    expect(f.publisher.admissionFaulted, isTrue);
  });

  test('latest lookup and receipt cannot cross owner, reread, kind or admission', () async {
    final f = _Fixture();
    final other = _Fixture();
    await f.publish(vehicleKind, 'g1');
    await other.publish(vehicleKind, 'g1');
    final first = await f.receipt(vehicleKind);
    await other.receipt(vehicleKind);
    expect(other.lookup(first, InventoryIdentifierKind.vehicleId, ['v1']).status,
        InventoryLookupStatus.denied);
    final result = f.lookup(first, InventoryIdentifierKind.vehicleId, ['v1']);
    final newer = f.lookup(first, InventoryIdentifierKind.vehicleId, ['v1']);
    expect(f.select(result, 'v1').status, InventorySelectionStatus.denied);
    await f.read(gpsKind);
    expect(f.select(newer, 'v1').status, InventorySelectionStatus.denied);
    expect(f.lookup(first, InventoryIdentifierKind.vehicleId, ['v1']).status,
        InventoryLookupStatus.denied);
    final second = await f.receipt(vehicleKind);
    f.ticket = f.publisher.activate(f.partition)!;
    expect(f.lookup(second, InventoryIdentifierKind.vehicleId, ['v1']).status,
        InventoryLookupStatus.denied);
  });

  test('failed refresh invalidates receipt but retained generation can be read anew', () async {
    final f = _Fixture();
    await f.publish(vehicleKind, 'g1');
    final v = await f.receipt(vehicleKind);
    final result = f.lookup(v, InventoryIdentifierKind.vehicleId, ['v1']);
    f.source.onSummary = (_) => const Result.error(NetworkFailure());
    expect(await f.run(gpsKind, 'g1'), isA<Err<InventoryPublicationOutcome>>());
    expect(f.select(result, 'v1').status, InventorySelectionStatus.denied);
    final retained = await f.receipt(vehicleKind);
    expect(retained.identity.generationId, 'g1');
    expect(f.lookup(retained, InventoryIdentifierKind.vehicleId, ['v1']).status,
        InventoryLookupStatus.uniqueCandidate);
  });

  test('epoch change never falls back and previous receipt remains denied', () async {
    final f = _Fixture();
    await f.publish(vehicleKind, 'g1');
    final v = await f.receipt(vehicleKind);
    final other = scope(epoch: 'epoch-b');
    final replacement = f.publisher.activate(other)!;
    expect((await f.publisher.readActive(replacement, other, vehicleKind)
        as Ok<InventoryCacheReceipt?>).value, isNull);
    expect((await f.read(vehicleKind) as Err<InventoryCacheReceipt?>).failure,
        const AuthorizationFailure());
    expect(f.publisher.lookup(replacement, v, InventoryIdentifierKind.vehicleId, ['v1']).status,
        InventoryLookupStatus.denied);
  });

  test('pending read excludes refresh and terminal drain discards late receipt', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final f = _Fixture(beforeReadReturn: () async {
      entered.complete();
      await release.future;
    });
    await f.publish(vehicleKind, 'g1');
    final pending = f.read(vehicleKind);
    await entered.future;
    expect(await f.publish(gpsKind, 'g1'), InventoryPublicationOutcome.busy);
    expect(f.publisher.activate(f.partition), isNull);
    final closing = f.publisher.drainAndClose();
    var closed = false;
    unawaited(closing.then((_) { closed = true; }));
    expect(closed, isFalse);
    release.complete();
    expect((await pending as Err<InventoryCacheReceipt?>).failure, const CancelledFailure());
    expect(await closing, InventoryFixtureCloseOutcome.closed);
  });

  test('read-return fault requires review and never appears as no-cache', () async {
    final f = _Fixture(beforeReadReturn: () async => throw StateError('fixture read fault'));
    await f.publish(gpsKind, 'g1');
    expect((await f.read(gpsKind) as Err<InventoryCacheReceipt?>).failure, const StorageFailure());
    expect(f.publisher.reviewRequired, isTrue);
    expect(f.publisher.activate(f.partition), isNull);
    expect((await f.read(vehicleKind) as Err<InventoryCacheReceipt?>).failure, const StorageFailure());
    expect((await f.audit(gpsKind)).activeGeneration, 'g1');
  });

  test('reentrant capture and clock callbacks cannot publish or retain revoked result', () async {
    final f = _Fixture();
    await f.publish(vehicleKind, 'g1');
    final receipt = await f.receipt(vehicleKind);
    Iterable<String?> captures() sync* {
      expect(f.publisher.activate(f.partition), isNull);
      f.publisher.revoke();
      yield 'v1';
    }
    expect(f.lookup(receipt, InventoryIdentifierKind.vehicleId, captures()).status,
        InventoryLookupStatus.denied);
    f.ticket = f.publisher.activate(f.partition)!;
    final next = await f.receipt(vehicleKind);
    f.clock = () {
      expect(f.publisher.activate(f.partition), isNull);
      f.publisher.revoke();
      return anchor.add(const Duration(days: 1));
    };
    expect(f.lookup(next, InventoryIdentifierKind.vehicleId, ['v1']).status,
        InventoryLookupStatus.denied);
    f.clock = null;
    f.ticket = f.publisher.activate(f.partition)!;
    expect(f.lookup(await f.receipt(vehicleKind), InventoryIdentifierKind.vehicleId, ['v1']).status,
        InventoryLookupStatus.uniqueCandidate);
  });

  test('pair distinguishes absent kind from observed empty and pins both identities', () async {
    final f = _Fixture();
    final absent = await f.pair();
    expect(absent.vehicleIdentity, isNull);
    expect(absent.gpsIdentity, isNull);
    expect(f.observe(absent, 'd1').status, InventoryAssignmentProjectionStatus.noCache);
    f.source.empty = true;
    await f.publish(vehicleKind, 'v-gen');
    final half = await f.pair();
    expect(half.vehicleEmpty, isTrue);
    expect(half.gpsEmpty, isNull);
    expect(f.observe(half, 'd1').evidence, isNull);
    await f.publish(gpsKind, 'g-gen');
    final pair = await f.pair();
    expect(pair.vehicleIdentity, f.id(vehicleKind, 'v-gen'));
    expect(pair.gpsIdentity, f.id(gpsKind, 'g-gen'));
    expect(pair.vehicleEmpty, isTrue);
    expect(pair.gpsEmpty, isTrue);
    expect(pair.vehicleCoverage, InventoryCoverage.completeObserved);
    expect(pair.gpsCoverage, InventoryCoverage.unverified);
    expect(pair.gpsUnassignedInterval!.from.isBefore(pair.gpsListInterval!.through), isFalse);
    final result = f.observe(pair, 'd1');
    expect(result.status, InventoryAssignmentProjectionStatus.observed);
    expect(result.evidence!.observation, InventoryAssignmentObservation.unknown);
    expect(result.evidence!.deviceObserved, isFalse);
  });

  test('explicit link plus unassigned evidence is conflict even for inactive records', () async {
    final f = _Fixture();
    await f.publishBoth();
    final pair = await f.pair();
    final result = f.observe(pair, 'd1');
    final e = result.evidence!;
    expect(result.status, InventoryAssignmentProjectionStatus.observed);
    expect(e.observation, InventoryAssignmentObservation.conflict);
    expect(e.conflicts, [InventoryAssignmentConflict.linkedAndUnassigned]);
    expect(e.linkedVehicleIds, ['v1']);
    expect(e.deviceActive, isFalse);
    expect(e.unassignedObserved, isTrue);
    expect(e.vehicleIdentity, pair.vehicleIdentity);
    expect(e.gpsIdentity, pair.gpsIdentity);
    expect(e.vehicleInterval.from, pair.vehicleInterval!.from);
    expect(e.vehicleInterval.through, pair.vehicleInterval!.through);
    expect(e.gpsListInterval.from, pair.gpsListInterval!.from);
    expect(e.gpsUnassignedInterval.through, pair.gpsUnassignedInterval!.through);
    expect(e.vehicleCoverage, InventoryCoverage.completeObserved);
    expect(e.gpsCoverage, InventoryCoverage.unverified);
    expect(() => e.linkedVehicleIds.clear(), throwsUnsupportedError);
    expect(() => e.conflicts.clear(), throwsUnsupportedError);
  });

  test('only explicit linkage gives observedAssigned, never alternate ID join', () async {
    final f = _Fixture();
    f.source.onSummary = (r) => Result.ok(InventoryUnassignedResponse(request: r, rows: []));
    f.source.onGps = (r) => Result.ok(InventoryGpsPage(request: r,
      rows: r.page == 1 ? [gpsRow(), gpsRow(id: 'd2')] : []));
    await f.publishBoth();
    final pair = await f.pair();
    final linked = f.observe(pair, 'd1').evidence!;
    expect(linked.observation, InventoryAssignmentObservation.observedAssigned);
    expect(linked.unassignedObserved, isFalse);
    final other = f.observe(pair, 'd2').evidence!;
    expect(other.deviceObserved, isTrue);
    expect(other.observation, InventoryAssignmentObservation.unknown);
    expect(other.linkedVehicleIds, isEmpty);
    expect(f.observe(pair, 'D1').evidence!.observation, InventoryAssignmentObservation.unknown);
  });

  test('unassigned-only observation never establishes eligibility', () async {
    final f = _Fixture();
    f.source.onVehicle = (r) => Result.ok(InventoryVehiclePage(request: r,
      page: r.page, limit: r.limit, total: 1, rows: [vehicleRow(deviceId: null)]));
    await f.publishBoth();
    final e = f.observe(await f.pair(), 'd1').evidence!;
    expect(e.observation, InventoryAssignmentObservation.observedUnassigned);
    expect(e.deviceObserved, isTrue);
    expect(e.deviceActive, isFalse);
    expect(e.linkedVehicleIds, isEmpty);
  });

  test('vehicle link survives absent GPS observation without asserting physical presence', () async {
    final f = _Fixture();
    f.source.onGps = (r) => Result.ok(InventoryGpsPage(request: r, rows: []));
    await f.publishBoth();
    final e = f.observe(await f.pair(), 'd1').evidence!;
    expect(e.observation, InventoryAssignmentObservation.observedAssigned);
    expect(e.deviceObserved, isFalse);
    expect(e.deviceActive, isNull);
    expect(e.unassignedObserved, isFalse);
    expect(e.linkedVehicleIds, ['v1']);
  });

  test('multiple links and mismatched literal external ID retain separate conflicts', () async {
    final f = _Fixture();
    f.source.onVehicle = (r) => Result.ok(InventoryVehiclePage(request: r,
      page: r.page, limit: r.limit, total: 2, rows: [
        vehicleRow(id: 'v2', linkedExternal: '000AB'), vehicleRow(),
      ]));
    await f.publishBoth();
    final e = f.observe(await f.pair(), 'd1').evidence!;
    expect(e.observation, InventoryAssignmentObservation.conflict);
    expect(e.linkedVehicleIds, ['v1', 'v2']);
    expect(e.conflicts, InventoryAssignmentConflict.values);
  });

  test('both per-kind freshness policies required and oldest observation expires', () async {
    final unknown = _Fixture(gpsAge: null);
    await unknown.publishBoth();
    final withheld = unknown.observe(await unknown.pair(), 'd1');
    expect(withheld.status, InventoryAssignmentProjectionStatus.unknownFreshness);
    expect(withheld.evidence, isNull);
    final stale = _Fixture(vehicleAge: const Duration(seconds: 5));
    await stale.publishBoth();
    final pair = await stale.pair();
    stale.clock = () => pair.vehicleInterval!.from.add(const Duration(seconds: 5));
    final result = stale.observe(pair, 'd1');
    expect(result.status, InventoryAssignmentProjectionStatus.stale);
    expect(result.evidence, isNull);
  });

  test('paired projection uses one shared sample and latches rollback', () async {
    final f = _Fixture();
    await f.publishBoth();
    final pair = await f.pair();
    var calls = 0;
    f.clock = () {
      calls++;
      return anchor.add(const Duration(seconds: 1));
    };
    expect(f.observe(pair, 'd1').status, InventoryAssignmentProjectionStatus.observed);
    expect(calls, 1);
    f.clock = () => anchor;
    expect(f.observe(pair, 'd1').status, InventoryAssignmentProjectionStatus.unknownFreshness);
    f.clock = () => anchor.add(const Duration(seconds: 2));
    expect(f.observe(await f.pair(), 'd1').evidence, isNull);
  });

  test('pair cannot cross owner or survive reread, refresh, or reentry', () async {
    final f = _Fixture();
    final other = _Fixture();
    await f.publishBoth();
    await other.publishBoth();
    final pair = await f.pair();
    await other.pair();
    expect(other.observe(pair, 'd1').status, InventoryAssignmentProjectionStatus.denied);
    final newer = await f.pair();
    expect(f.observe(pair, 'd1').evidence, isNull);
    await f.read(vehicleKind);
    expect(f.observe(newer, 'd1').evidence, isNull);
    final latest = await f.pair();
    await f.publish(vehicleKind, 'v2-gen', previous: 'v-gen');
    expect(f.observe(latest, 'd1').evidence, isNull);
    final replaced = await f.pair();
    expect(replaced.vehicleIdentity!.generationId, 'v2-gen');
    expect(replaced.gpsIdentity!.generationId, 'g-gen');
    f.ticket = f.publisher.activate(f.partition)!;
    expect(f.observe(replaced, 'd1').status, InventoryAssignmentProjectionStatus.denied);
  });

  test('pair read settles before drain and never exposes revoked late receipt', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final f = _Fixture(beforeReadReturn: () async {
      entered.complete();
      await release.future;
    });
    await f.publishBoth();
    final pending = f.readPair();
    await entered.future;
    expect(await f.publish(vehicleKind, 'v2-gen', previous: 'v-gen'),
        InventoryPublicationOutcome.busy);
    expect((await f.read(gpsKind) as Err<InventoryCacheReceipt?>).failure,
        const InvalidOperationFailure());
    final closing = f.publisher.drainAndClose();
    release.complete();
    expect((await pending as Err<InventoryPairReceipt>).failure, const CancelledFailure());
    expect(await closing, InventoryFixtureCloseOutcome.closed);
  });

  test('paired read fault takes review precedence over concurrent revocation', () async {
    late _Fixture f;
    f = _Fixture(beforeReadReturn: () async {
      f.publisher.revoke();
      throw StateError('fixture pair fault');
    });
    await f.publishBoth();
    expect((await f.readPair() as Err<InventoryPairReceipt>).failure, const StorageFailure());
    expect(f.publisher.reviewRequired, isTrue);
    expect(f.publisher.activate(f.partition), isNull);
    expect((await f.audit(vehicleKind)).activeGeneration, 'v-gen');
    expect((await f.audit(gpsKind)).activeGeneration, 'g-gen');
  });

  test('paired clock callback cannot reenter or publish a revoked observation', () async {
    final f = _Fixture();
    await f.publishBoth();
    final pair = await f.pair();
    f.clock = () {
      expect(f.publisher.activate(f.partition), isNull);
      f.publisher.revoke();
      return anchor.add(const Duration(days: 1));
    };
    expect(f.observe(pair, 'd1').status, InventoryAssignmentProjectionStatus.denied);
    f.clock = null;
    f.ticket = f.publisher.activate(f.partition)!;
    expect(f.observe(await f.pair(), 'd1').status, InventoryAssignmentProjectionStatus.observed);
  });

  test('foreign epoch never combines retained generations', () async {
    final f = _Fixture();
    await f.publishBoth();
    final previous = await f.pair();
    final other = scope(epoch: 'epoch-b');
    final ticket = f.publisher.activate(other)!;
    final pair = (await f.publisher.readPair(ticket, other) as Ok<InventoryPairReceipt>).value;
    expect(pair.vehicleIdentity, isNull);
    expect(pair.gpsIdentity, isNull);
    expect(f.publisher.observeAssignment(ticket, previous, 'd1').evidence, isNull);
    expect((await f.readPair() as Err<InventoryPairReceipt>).failure, const AuthorizationFailure());
  });

  test('wrong namespace supersedes prior selection and bounded exact IDs required', () async {
    final f = _Fixture();
    await f.publishBoth();
    final v = await f.receipt(vehicleKind);
    final valid = f.lookup(v, InventoryIdentifierKind.vehicleId, ['v1']);
    expect(f.lookup(v, InventoryIdentifierKind.deviceId, ['d1']).status, InventoryLookupStatus.denied);
    expect(f.select(valid, 'v1').status, InventorySelectionStatus.denied);
    for (final id in ['v1 ', 'x' * 129, 'v/1']) {
      final result = f.lookup(v, InventoryIdentifierKind.vehicleId, ['v1']);
      expect(f.select(result, id).status, InventorySelectionStatus.invalidSelection);
    }
    final pair = await f.pair();
    expect(f.observe(pair, 'd1 ').status, InventoryAssignmentProjectionStatus.invalidInput);
    expect(f.observe(pair, 'x' * 129).evidence, isNull);
  });

  test('failed GPS completion rollback blocks admission and retains prior pointers', () async {
    final f = _Fixture();
    await f.publishBoth();
    final pair = await f.pair();
    f.clock = () => anchor.add(const Duration(seconds: 2));
    f.source.onSummary = (_) {
      f.clock = () => anchor.add(const Duration(seconds: 1));
      return const Result.error(NetworkFailure());
    };
    expect((await f.run(gpsKind, 'g2', previous: 'g-gen')
        as Err<InventoryPublicationOutcome>).failure, const SecurityFailure());
    expect(f.publisher.admissionFaulted, isTrue);
    expect(f.publisher.reviewRequired, isFalse);
    expect(f.observe(pair, 'd1').evidence, isNull);
    expect((await f.audit(vehicleKind)).activeGeneration, 'v-gen');
    expect((await f.audit(gpsKind)).activeGeneration, 'g-gen');
    expect(f.publisher.activate(f.partition), isNull);
  });
}
