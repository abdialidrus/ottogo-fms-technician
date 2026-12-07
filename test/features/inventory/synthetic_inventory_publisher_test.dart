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

const vehicleKind = InventoryGenerationKind.vehicle;
const gpsKind = InventoryGenerationKind.gps;

InventoryCandidatePartition scope({String epoch = 'epoch-a'}) {
  final binding = InventoryCandidatePartition.fixtureBinding;
  return InventoryCandidatePartition(binding: binding,
    workspace: WorkspaceIdentity(owner: binding.owner, organizationId: 'org-a',
      groupId: 'group-a', epoch: epoch));
}

final anchor = DateTime.utc(2026, 1, 1, 0, 0, 0, 0, 123);

InventoryVehicleRow vehicleRow() => InventoryVehicleRow(
  id: 'v1', organizationId: 'org-a', groupIds: ['other', 'group-a'],
  active: false, plateNumber: 'B 1234 XYZ', name: '', vin: '000V',
  type: InventoryLabelReference(id: 'type-a'),
  model: InventoryLabelReference(id: 'model-a', label: ''),
  device: InventoryDeviceLink(id: 'd1', externalId: '000Ab'),
  gpsPlacement: 'fixture', fuelSource: 'fixture-other',
  createdAt: anchor, updatedAt: anchor,
  meter: InventoryMeterReference(vehicleId: 'v1', hourMeter: -1.25,
    hourMeterUpdatedAt: anchor, currentOdometerKm: 0, hourMeterBase: 1,
    deviceDistanceBaseKm: 1.5, odometerSource: '', updatedAt: anchor),
);

InventoryGpsObservation gpsRow() => InventoryGpsObservation(
  id: 'd1', active: false,
  groups: [InventoryGpsGroup(id: 'group-a', organizationId: 'org-a', active: true)],
  externalId: '000Ab', dataSourceId: 'source-a', simNumber: '001234',
  model: '', protocol: 'fixture', isPlugAndPlay: false, createdAt: anchor,
);

final class _Source implements SyntheticInventoryPageSource {
  final vehicleRequests = <InventoryPageRequest>[];
  final gpsRequests = <InventoryPageRequest>[];
  final summaryRequests = <InventoryUnassignedRequest>[];
  final signals = <InventoryStageCancellation>[];
  FutureOr<Result<InventoryVehiclePage>> Function(InventoryPageRequest)? onVehicle;
  FutureOr<Result<InventoryUnassignedResponse>> Function(InventoryUnassignedRequest)? onSummary;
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
  _Fixture({Future<void> Function()? beforePointer, Future<void> Function()? afterCommit}) {
    publisher = SyntheticInventoryPublisher(source: source,
      clock: () => clock?.call() ?? anchor.add(Duration(microseconds: ticks++)),
      beforePointerForTest: beforePointer, afterCommitForTest: afterCommit);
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
}
