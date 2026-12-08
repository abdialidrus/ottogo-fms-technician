import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/workspace_admission.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/data/synthetic_fuel_publisher.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_limits.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_draft.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_ports.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_review.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_snapshot.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_stage_observations.dart';

final anchor = DateTime.utc(2026, 1, 1, 0, 0, 0, 0, 123);

FuelCandidatePartition scope({String epoch = 'epoch-a'}) {
  final binding = FuelCandidatePartition.fixtureBinding;
  return FuelCandidatePartition(binding: binding,
    workspace: WorkspaceIdentity(owner: binding.owner, organizationId: 'org-a',
      groupId: 'group-a', epoch: epoch));
}

final class _Source implements SyntheticFuelObservationSource {
  final requests = <FuelObservationRequest>[];
  final signals = <FuelStageCancellation>[];
  bool empty = false;
  bool active = true;
  double capacity = 120.25;
  String? label;
  List<String>? groups;
  FutureOr<Result<FuelVehicleResponse>> Function(FuelObservationRequest)? onVehicle;
  FutureOr<Result<FuelPointsResponse>> Function(FuelObservationRequest)? onPoints;

  FuelVehicleResponse vehicleResponse(FuelObservationRequest r) => FuelVehicleResponse(
    request: r, vehicle: FuelCandidateVehicle(id: r.identity.target.vehicleId,
      organizationId: r.identity.target.partition.workspace.organizationId,
      groupIds: groups ?? ['other', r.identity.target.partition.workspace.groupId], active: active));

  @override
  Future<Result<FuelVehicleResponse>> vehicle(
    FuelObservationRequest request, FuelStageCancellation cancellation,
  ) async {
    requests.add(request);
    signals.add(cancellation);
    return onVehicle == null ? Result.ok(vehicleResponse(request)) : await onVehicle!(request);
  }

  @override
  Future<Result<FuelMasterResponse>> master(
    FuelObservationRequest request, FuelStageCancellation cancellation,
  ) async {
    requests.add(request);
    signals.add(cancellation);
    final t = request.identity.target;
    return Result.ok(FuelMasterResponse(request: request, preview: [],
      master: FuelCandidateMaster(id: t.calibrationId, vehicleId: t.vehicleId,
        nestedVehicleId: t.vehicleId, organizationId: t.partition.workspace.organizationId,
        active: active, vehicleActive: active, tankCapacityL: capacity,
        createdAt: anchor, plateNumber: '', vehicleName: label)));
  }

  @override
  Future<Result<FuelPointsResponse>> points(
    FuelObservationRequest request, FuelStageCancellation cancellation,
  ) async {
    requests.add(request);
    signals.add(cancellation);
    if (onPoints != null) return await onPoints!(request);
    final c = request.identity.target.calibrationId;
    return Result.ok(FuelPointsResponse(request: request, points: empty ? [] : [
      FuelCandidatePoint(id: 'p2', calibrationId: c, active: false, createdAt: anchor,
        measurement: FuelCandidateMeasurement(mv: 1250.25, liters: -1.25)),
      FuelCandidatePoint(id: 'p1', calibrationId: c, active: true, createdAt: anchor,
        measurement: FuelCandidateMeasurement(mv: 9007199254740993, liters: 0)),
    ]));
  }
}

final class _Fixture {
  _Fixture({Future<void> Function()? beforePointer, Future<void> Function()? afterCommit,
    Future<void> Function()? beforeReadReturn,
    Duration? maximumAge = const Duration(minutes: 5)}) {
    publisher = SyntheticFuelPublisher(source: source,
      clock: () => clock?.call() ?? anchor.add(Duration(microseconds: ticks++)),
      beforePointerForTest: beforePointer, afterCommitForTest: afterCommit,
      beforeReadReturnForTest: beforeReadReturn, fixtureMaximumAge: maximumAge);
    ticket = publisher.activate(partition)!;
    addTearDown(publisher.drainAndClose);
  }
  final partition = scope();
  final source = _Source();
  late final SyntheticFuelPublisher publisher;
  late WorkspaceTicket ticket;
  DateTime Function()? clock;
  int ticks = 0;
  FuelSnapshotReceipt? _lastSnapshot;
  final _stepReceipts = Expando<FuelDraftReceipt>();
  FuelCandidateTarget target({String vehicle = 'v1', String calibration = 'c1',
    FuelCandidatePartition? selected}) => FuelCandidateTarget(
      partition: selected ?? partition, vehicleId: vehicle, calibrationId: calibration);
  FuelSnapshotIdentity id(String id, {FuelCandidateTarget? selected}) =>
      FuelSnapshotIdentity(target: selected ?? target(), generationId: id);
  Future<Result<FuelSnapshotPublicationOutcome>> run(String next,
    {String? previous, FuelCandidateTarget? selected}) =>
      publisher.refreshAndPublish(ticket, FuelSnapshotPublicationRequest(
        next: id(next, selected: selected),
        expectedPrevious: previous == null ? null : id(previous, selected: selected)));
  Future<FuelSnapshotPublicationOutcome> publish(String next,
    {String? previous, FuelCandidateTarget? selected}) async =>
      (await run(next, previous: previous, selected: selected)
        as Ok<FuelSnapshotPublicationOutcome>).value;
  Future<Result<FuelSnapshotReceipt?>> read({FuelCandidateTarget? selected}) =>
      publisher.readActive(ticket, selected ?? target());
  Future<FuelSnapshotReceipt> receipt({FuelCandidateTarget? selected}) async {
    final value = (await read(selected: selected) as Ok<FuelSnapshotReceipt?>).value!;
    _lastSnapshot = value;
    return value;
  }
  Future<FuelSnapshotAudit> audit({FuelCandidateTarget? selected}) =>
      publisher.auditForTest(selected ?? target());
  FuelDraftCreationRequest creation({String original = 's1', String draft = 'd1',
    FuelCandidateTarget? selected}) => FuelDraftCreationRequest(
      original: id(original, selected: selected),
      initial: FuelRevisionIdentity(draft: FuelDraftIdentity(target: selected ?? target(),
        draftId: draft), revisionId: 'r0'));
  Future<FuelDraftCommitOutcome> create({String original = 's1', String draft = 'd1',
    FuelCandidateTarget? selected}) async =>
      (await publisher.createDraft(ticket, creation(original: original, draft: draft,
        selected: selected), receipt: _lastSnapshot) as Ok<FuelDraftCommitOutcome>).value;
  Future<Result<FuelDraftReceipt?>> readDraft({FuelCandidateTarget? selected}) =>
      publisher.readDraft(ticket, selected ?? target());
  Future<FuelDraftReceipt> draftReceipt({FuelCandidateTarget? selected}) async =>
      (await readDraft(selected: selected) as Ok<FuelDraftReceipt?>).value!;
  Future<void> startDraft() async {
    expect(await publish('s1'), FuelSnapshotPublicationOutcome.committedCurrent);
    await receipt();
    expect(await create(), FuelDraftCommitOutcome.committedCurrent);
  }
  FuelRevisionStep step(FuelDraftReceipt r, String next, FuelLocalChange change) {
    final value = FuelRevisionStep(expected: r.revision, next: FuelRevisionIdentity(
      draft: r.identity, revisionId: next), change: change);
    _stepReceipts[value] = r;
    return value;
  }
  Future<FuelDraftCommitOutcome> change(FuelRevisionStep step) async =>
      (await publisher.changeDraft(ticket, step, receipt: _stepReceipts[step])
        as Ok<FuelDraftCommitOutcome>).value;
  FuelDraftProjection project(FuelDraftReceipt r) => publisher.projectDraft(ticket, r);
  FuelReviewProjection review(FuelDraftReceipt r) => publisher.reviewDraft(ticket, r);
}

FuelUpsertEdit appendEdit(String id, {num liters = 15}) => FuelUpsertEdit(
  FuelLocalEdit.append(id: FuelLocalEditId(id),
    measurement: FuelCandidateMeasurement(mv: 9007199254740993, liters: liters)));
FuelUpsertEdit correctEdit(String id, String point, {num liters = 15}) => FuelUpsertEdit(
  FuelLocalEdit.correction(id: FuelLocalEditId(id), targetPointId: point,
    measurement: FuelCandidateMeasurement(mv: 1250.25, liters: liters)));

final class _FabricatedDraftToken implements FuelDraftReadToken {}
final class _FabricatedSnapshotToken implements FuelSnapshotReadToken {}

void main() {
  test('first publication reconstructs tagged points, ordered groups and metadata', () async {
    final f = _Fixture();
    expect(await f.publish('s1'), FuelSnapshotPublicationOutcome.committedCurrent);
    final receipt = await f.receipt();
    expect(receipt.identity, f.id('s1'));
    expect(receipt.manifest.pointCount, 2);
    expect(receipt.manifest.completenessVerified, isFalse);
    expect(receipt.manifest.observedFrom, anchor);
    expect(receipt.manifest.observedThrough, anchor.add(const Duration(microseconds: 5)));
    expect(f.publisher.isCurrentReceipt(f.ticket, receipt), isTrue);
    final audit = await f.audit();
    expect(audit.activeGeneration, 's1');
    expect(audit.generationCount, 1);
    expect(audit.pointCount, 2);
    expect(audit.groupCount, 2);
  });

  test('confirmed absence differs from observed empty and inactive snapshot', () async {
    final f = _Fixture();
    expect((await f.read() as Ok<FuelSnapshotReceipt?>).value, isNull);
    f.source.empty = true;
    f.source.active = false;
    expect(await f.publish('s1'), FuelSnapshotPublicationOutcome.committedCurrent);
    final r = await f.receipt();
    expect(r.isEmpty, isTrue);
    expect(r.calibrationActive, isFalse);
    expect(r.vehicleActive, isFalse);
    expect(r.manifest.coverage, FuelPointCoverage.unverified);
  });

  test('independent target CAS retains prior generations and other pointers', () async {
    final f = _Fixture();
    final other = f.target(vehicle: 'v2'), another = f.target(calibration: 'c2');
    for (final t in [f.target(), other, another]) {
      expect(await f.publish('s1', selected: t), FuelSnapshotPublicationOutcome.committedCurrent);
    }
    expect(await f.publish('s2', previous: 's1'), FuelSnapshotPublicationOutcome.committedCurrent);
    final audit = await f.audit();
    expect(audit.generationCount, 2);
    expect(audit.pointCount, 4);
    expect(audit.activeGeneration, 's2');
    for (final t in [other, another]) {
      expect((await f.audit(selected: t)).activeGeneration, 's1');
      expect((await f.audit(selected: t)).generationCount, 1);
    }
  });

  test('mismatch and retired generation reuse do not change persisted state', () async {
    final f = _Fixture();
    await f.publish('s1');
    await f.publish('s2', previous: 's1');
    expect(await f.publish('s3'), FuelSnapshotPublicationOutcome.previousMismatch);
    expect(await f.publish('s3', previous: 's1'), FuelSnapshotPublicationOutcome.previousMismatch);
    expect(await f.publish('s1', previous: 's2'), FuelSnapshotPublicationOutcome.previousMismatch);
    expect((await f.audit()).generationCount, 2);
    expect((await f.audit()).activeGeneration, 's2');
    expect(f.publisher.reviewRequired, isFalse);
  });

  test('foreign epoch and old ticket denied without fetch or fallback', () async {
    final f = _Fixture();
    final other = f.target(selected: scope(epoch: 'epoch-b'));
    expect(await f.publish('s1', selected: other), FuelSnapshotPublicationOutcome.denied);
    expect(f.source.requests, isEmpty);
    await f.publish('s1');
    final first = await f.receipt();
    f.ticket = f.publisher.activate(other.partition)!;
    expect((await f.read(selected: other) as Ok<FuelSnapshotReceipt?>).value, isNull);
    expect((await f.read() as Err<FuelSnapshotReceipt?>).failure, const AuthorizationFailure());
    expect(f.publisher.isCurrentReceipt(f.ticket, first), isFalse);
  });

  test('new read and failed refresh invalidate receipt without deleting prior data', () async {
    final f = _Fixture();
    await f.publish('s1');
    final first = await f.receipt();
    final second = await f.receipt();
    expect(f.publisher.isCurrentReceipt(f.ticket, first), isFalse);
    expect(f.publisher.isCurrentReceipt(f.ticket, second), isTrue);
    f.source.onPoints = (_) => const Result.error(NetworkFailure());
    expect((await f.run('s2', previous: 's1') as Err<FuelSnapshotPublicationOutcome>).failure,
      const NetworkFailure());
    expect(f.publisher.isCurrentReceipt(f.ticket, second), isFalse);
    expect((await f.receipt()).identity.generationId, 's1');
    expect((await f.audit()).generationCount, 1);
  });

  test('receipt cannot cross owner or survive same workspace reentry', () async {
    final f = _Fixture(), other = _Fixture();
    await f.publish('s1');
    await other.publish('s1');
    final receipt = await f.receipt();
    await other.receipt();
    expect(other.publisher.isCurrentReceipt(other.ticket, receipt), isFalse);
    final old = f.ticket;
    f.ticket = f.publisher.activate(f.partition)!;
    expect(f.publisher.isCurrentReceipt(f.ticket, receipt), isFalse);
    expect((await f.publisher.readActive(old, f.target()) as Err<FuelSnapshotReceipt?>).failure,
      const AuthorizationFailure());
  });

  test('current authorization failure blocks future admission and preserves cache', () async {
    final f = _Fixture();
    await f.publish('s1');
    final receipt = await f.receipt();
    f.source.onPoints = (_) => const Result.error(AuthorizationFailure());
    expect((await f.run('s2', previous: 's1') as Err<FuelSnapshotPublicationOutcome>).failure,
      const AuthorizationFailure());
    expect(f.publisher.admissionFaulted, isTrue);
    expect(f.publisher.reviewRequired, isFalse);
    expect(f.publisher.activate(f.partition), isNull);
    expect(f.publisher.isCurrentReceipt(f.ticket, receipt), isFalse);
    expect((await f.audit()).activeGeneration, 's1');
  });

  test('owner clock high water spans targets and typed failed completion', () async {
    final f = _Fixture();
    await f.publish('s1');
    f.clock = () => anchor.add(const Duration(seconds: 2));
    f.source.onPoints = (_) {
      f.clock = () => anchor.add(const Duration(seconds: 1));
      return const Result.error(NetworkFailure());
    };
    final other = f.target(vehicle: 'v2');
    expect((await f.run('s1', selected: other) as Err<FuelSnapshotPublicationOutcome>).failure,
      const SecurityFailure());
    expect(f.publisher.admissionFaulted, isTrue);
    expect((await f.audit()).activeGeneration, 's1');
    expect((await f.audit(selected: other)).generationCount, 0);
  });

  test('busy excludes other target and drain waits for pending source', () async {
    final f = _Fixture();
    final gate = Completer<Result<FuelVehicleResponse>>();
    f.source.onVehicle = (_) => gate.future;
    final pending = f.publish('s1');
    expect(await f.publish('s1', selected: f.target(vehicle: 'v2')), FuelSnapshotPublicationOutcome.busy);
    expect((await f.read() as Err<FuelSnapshotReceipt?>).failure, const InvalidOperationFailure());
    final closing = f.publisher.drainAndClose();
    expect(identical(closing, f.publisher.drainAndClose()), isTrue);
    var closed = false;
    unawaited(closing.then((_) { closed = true; }));
    await f.source.signals.single.whenCancelled;
    expect(closed, isFalse);
    gate.complete(Result.ok(f.source.vehicleResponse(f.source.requests.single)));
    expect(await pending, FuelSnapshotPublicationOutcome.denied);
    expect(await closing, FuelFixtureCloseOutcome.closed);
  });

  test('prepointer fault preserves earlier pointer and latches review', () async {
    var fail = false;
    final f = _Fixture(beforePointer: () async {
      if (fail) throw StateError('fixture prepointer fault');
    });
    await f.publish('s1');
    fail = true;
    expect(await f.publish('s2', previous: 's1'), FuelSnapshotPublicationOutcome.requiresReview);
    expect((await f.audit()).activeGeneration, 's1');
    expect((await f.audit()).generationCount, 1);
    expect(f.publisher.reviewRequired, isTrue);
    expect(f.publisher.activate(f.partition), isNull);
  });

  test('revocation before pointer requires review and no candidate root survives', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final f = _Fixture(beforePointer: () async {
      entered.complete();
      await release.future;
    });
    final pending = f.publish('s1');
    await entered.future;
    f.publisher.revoke();
    release.complete();
    expect(await pending, FuelSnapshotPublicationOutcome.requiresReview);
    expect((await f.audit()).generationCount, 0);
    expect((await f.audit()).activeGeneration, isNull);
  });

  test('acknowledged commit after revocation is hidden without review', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final f = _Fixture(afterCommit: () async {
      entered.complete();
      await release.future;
    });
    final pending = f.publish('s1');
    await entered.future;
    f.publisher.revoke();
    release.complete();
    expect(await pending, FuelSnapshotPublicationOutcome.committedHidden);
    expect((await f.audit()).activeGeneration, 's1');
    expect(f.publisher.reviewRequired, isFalse);
  });

  test('postcommit fault retains acknowledged snapshot but blocks owner', () async {
    final f = _Fixture(afterCommit: () async => throw StateError('fixture postcommit fault'));
    expect(await f.publish('s1'), FuelSnapshotPublicationOutcome.requiresReview);
    expect((await f.audit()).activeGeneration, 's1');
    expect(await f.publisher.drainAndClose(), FuelFixtureCloseOutcome.closedRequiresReview);
  });

  test('current programming fault propagates and blocks admission', () async {
    final f = _Fixture();
    await f.publish('s1');
    f.source.onPoints = (_) => throw StateError('fixture bug');
    await expectLater(f.run('s2', previous: 's1'), throwsStateError);
    expect(f.publisher.admissionFaulted, isTrue);
    expect(f.publisher.reviewRequired, isFalse);
    expect((await f.audit()).activeGeneration, 's1');
  });

  test('late read after revoke discarded and drain waits', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final f = _Fixture(beforeReadReturn: () async {
      entered.complete();
      await release.future;
    });
    await f.publish('s1');
    final pending = f.read();
    await entered.future;
    expect(await f.publish('s2', previous: 's1'), FuelSnapshotPublicationOutcome.busy);
    final closing = f.publisher.drainAndClose();
    release.complete();
    expect((await pending as Err<FuelSnapshotReceipt?>).failure, const CancelledFailure());
    expect(await closing, FuelFixtureCloseOutcome.closed);
  });

  test('read-return fault latches review rather than reporting absence', () async {
    final f = _Fixture(beforeReadReturn: () async => throw StateError('fixture read fault'));
    await f.publish('s1');
    expect((await f.read() as Err<FuelSnapshotReceipt?>).failure, const StorageFailure());
    expect(f.publisher.reviewRequired, isTrue);
    expect((await f.audit()).activeGeneration, 's1');
  });

  test('draft creation requires fresh current original and distinguishes absent from empty', () async {
    final f = _Fixture();
    expect((await f.readDraft() as Ok<FuelDraftReceipt?>).value, isNull);
    await f.publish('s1');
    expect(await f.create(), FuelDraftCommitOutcome.invalidIntent);
    final receipt = await f.receipt();
    expect(await f.create(), FuelDraftCommitOutcome.committedCurrent);
    expect(f.publisher.isCurrentReceipt(f.ticket, receipt), isFalse);
    final draft = await f.draftReceipt();
    expect(draft.originalIdentity, f.id('s1'));
    expect(draft.revision.revisionId, 'r0');
    expect(draft.revisionCount, 1);
    expect(draft.editCount, 0);
    expect(f.publisher.isCurrentDraftReceipt(f.ticket, draft), isTrue);
    await f.receipt();
    expect(await f.create(draft: 'd2'), FuelDraftCommitOutcome.alreadyExists);
  });

  test('unknown age, expired original and inactive original withhold creation', () async {
    final unknown = _Fixture(maximumAge: null);
    await unknown.publish('s1');
    await unknown.receipt();
    expect(await unknown.create(), FuelDraftCommitOutcome.invalidIntent);
    expect((await unknown.readDraft() as Ok<FuelDraftReceipt?>).value, isNull);
    final expired = _Fixture(maximumAge: const Duration(seconds: 1));
    await expired.publish('s1');
    final original = await expired.receipt();
    expired.clock = () => original.manifest.observedFrom.add(const Duration(seconds: 1));
    expect(await expired.create(), FuelDraftCommitOutcome.invalidIntent);
    final inactive = _Fixture();
    inactive.source.active = false;
    await inactive.publish('s1');
    await inactive.receipt();
    expect(await inactive.create(), FuelDraftCommitOutcome.invalidIntent);
  });

  test('revision replay preserves original after refresh and retired IDs', () async {
    final f = _Fixture();
    await f.startDraft();
    final r0 = await f.draftReceipt();
    expect(await f.change(f.step(r0, 'r1', appendEdit('l1'))), FuelDraftCommitOutcome.committedCurrent);
    final r1 = await f.draftReceipt();
    expect(await f.change(f.step(r1, 'r2', correctEdit('l2', 'p1'))), FuelDraftCommitOutcome.committedCurrent);
    final r2 = await f.draftReceipt();
    expect(await f.change(f.step(r2, 'r3', FuelDiscardEdit(FuelLocalEditId('l2')))),
      FuelDraftCommitOutcome.committedCurrent);
    f.source.empty = true;
    f.source.active = false;
    expect(await f.publish('s2', previous: 's1'), FuelSnapshotPublicationOutcome.committedCurrent);
    final recovered = await f.draftReceipt();
    expect(recovered.originalIdentity, f.id('s1'));
    expect(recovered.revision.revisionId, 'r3');
    expect(recovered.revisionCount, 4);
    expect(recovered.editCount, 1);
    expect(recovered.retiredCount, 1);
    expect(await f.change(f.step(recovered, 'r4', correctEdit('l2', 'p1'))),
      FuelDraftCommitOutcome.invalidIntent);
    final again = await f.draftReceipt();
    expect(await f.change(f.step(again, 'r4', correctEdit('l3', 'p1'))),
      FuelDraftCommitOutcome.committedCurrent);
    expect((await f.draftReceipt()).editCount, 2);
    expect((await f.audit()).activeGeneration, 's2');
  });

  test('stale revision and retired revision ID cannot overwrite committed edits', () async {
    final f = _Fixture();
    await f.startDraft();
    final r0 = await f.draftReceipt();
    final step = f.step(r0, 'r1', appendEdit('l1'));
    expect(await f.change(step), FuelDraftCommitOutcome.committedCurrent);
    expect(await f.change(step), FuelDraftCommitOutcome.staleRevision);
    final r1 = await f.draftReceipt();
    expect(await f.change(step), FuelDraftCommitOutcome.staleRevision);
    expect(await f.change(f.step(r1, 'r0', appendEdit('l2'))), FuelDraftCommitOutcome.invalidIntent);
    final recovered = await f.draftReceipt();
    expect(recovered.revision, r1.revision);
    expect(recovered.editCount, 1);
  });

  test('inactive original target, retarget and duplicate correction rejected', () async {
    final f = _Fixture();
    await f.startDraft();
    expect(await f.change(f.step(await f.draftReceipt(), 'r1', correctEdit('l1', 'p2'))),
      FuelDraftCommitOutcome.invalidIntent);
    expect(await f.change(f.step(await f.draftReceipt(), 'r1', correctEdit('l1', 'p1'))),
      FuelDraftCommitOutcome.committedCurrent);
    expect(await f.change(f.step(await f.draftReceipt(), 'r2', appendEdit('l1'))),
      FuelDraftCommitOutcome.invalidIntent);
    expect(await f.change(f.step(await f.draftReceipt(), 'r2', correctEdit('l2', 'p1'))),
      FuelDraftCommitOutcome.invalidIntent);
    expect((await f.draftReceipt()).revisionCount, 2);
  });

  test('receipt invalidation and epoch isolation preserve local history', () async {
    final f = _Fixture();
    await f.startDraft();
    final r0 = await f.draftReceipt();
    await f.change(f.step(r0, 'r1', appendEdit('l1')));
    final r1 = await f.draftReceipt();
    await f.read();
    expect(f.publisher.isCurrentDraftReceipt(f.ticket, r1), isFalse);
    expect(await f.change(f.step(r1, 'r2', appendEdit('l2'))), FuelDraftCommitOutcome.staleRevision);
    final other = f.target(selected: scope(epoch: 'epoch-b'));
    f.ticket = f.publisher.activate(other.partition)!;
    expect((await f.readDraft(selected: other) as Ok<FuelDraftReceipt?>).value, isNull);
    expect(await f.change(f.step(r1, 'r2', appendEdit('l2'))), FuelDraftCommitOutcome.denied);
    f.ticket = f.publisher.activate(f.partition)!;
    final restored = await f.draftReceipt();
    expect(restored.revision, r1.revision);
    expect(restored.editCount, 1);
  });

  test('clock rollback blocks edit admission without consuming a revision', () async {
    final f = _Fixture();
    await f.startDraft();
    final r0 = await f.draftReceipt();
    f.clock = () => anchor;
    final result = await f.publisher.changeDraft(f.ticket, f.step(r0, 'r1', appendEdit('l1')), receipt: r0);
    expect((result as Err<FuelDraftCommitOutcome>).failure, const SecurityFailure());
    expect(f.publisher.admissionFaulted, isTrue);
    expect(f.publisher.reviewRequired, isFalse);
  });

  test('old original remains editable locally under same current fixture admission', () async {
    final f = _Fixture(maximumAge: const Duration(seconds: 1));
    await f.startDraft();
    f.clock = () => anchor.add(const Duration(days: 1));
    final r0 = await f.draftReceipt();
    expect(await f.change(f.step(r0, 'r1', appendEdit('l1'))), FuelDraftCommitOutcome.committedCurrent);
    expect((await f.draftReceipt()).editCount, 1);
  });

  test('draft prepointer fault requires review and blocks read or retry', () async {
    var fail = false;
    final f = _Fixture(beforePointer: () async {
      if (fail) throw StateError('fixture draft failure');
    });
    await f.startDraft();
    final r0 = await f.draftReceipt();
    fail = true;
    final step = f.step(r0, 'r1', appendEdit('l1'));
    expect(await f.change(step), FuelDraftCommitOutcome.requiresReview);
    expect(f.publisher.reviewRequired, isTrue);
    expect(await f.change(step), FuelDraftCommitOutcome.denied);
    expect((await f.readDraft() as Err<FuelDraftReceipt?>).failure, const StorageFailure());
    expect((await f.audit()).activeGeneration, 's1');
  });

  test('draft acknowledged hidden commit can be reconstructed after reentry', () async {
    var pause = false;
    final entered = Completer<void>(), release = Completer<void>();
    final f = _Fixture(afterCommit: () async {
      if (pause) {
        entered.complete();
        await release.future;
      }
    });
    await f.startDraft();
    final r0 = await f.draftReceipt();
    pause = true;
    final pending = f.change(f.step(r0, 'r1', appendEdit('l1')));
    await entered.future;
    expect(await f.publish('s2', previous: 's1'), FuelSnapshotPublicationOutcome.busy);
    f.publisher.revoke();
    release.complete();
    expect(await pending, FuelDraftCommitOutcome.committedHidden);
    expect(f.publisher.reviewRequired, isFalse);
    f.ticket = f.publisher.activate(f.partition)!;
    final recovered = await f.draftReceipt();
    expect(recovered.revision.revisionId, 'r1');
    expect(recovered.editCount, 1);
  });

  test('draft read revocation discards late result and drains', () async {
    var pause = false;
    final entered = Completer<void>(), release = Completer<void>();
    final f = _Fixture(beforeReadReturn: () async {
      if (pause) {
        entered.complete();
        await release.future;
      }
    });
    await f.startDraft();
    pause = true;
    final pending = f.readDraft();
    await entered.future;
    final closing = f.publisher.drainAndClose();
    release.complete();
    expect((await pending as Err<FuelDraftReceipt?>).failure, const CancelledFailure());
    expect(await closing, FuelFixtureCloseOutcome.closed);
  });

  test('same-generation reread rejects stale creation token even with equal identities', () async {
    final f = _Fixture();
    await f.publish('s1');
    final old = await f.receipt();
    final current = await f.receipt();
    expect(old.identity, current.identity);
    expect((await f.publisher.createDraft(f.ticket, f.creation(), receipt: old)
        as Ok<FuelDraftCommitOutcome>).value, FuelDraftCommitOutcome.invalidIntent);
    expect(f.publisher.isCurrentReceipt(f.ticket, current), isTrue);
    expect(await f.create(), FuelDraftCommitOutcome.committedCurrent);
  });

  test('same-revision reread rejects stale dialog token and foreign owner token', () async {
    final f = _Fixture(), other = _Fixture();
    await f.startDraft();
    await other.startDraft();
    final old = await f.draftReceipt();
    final step = f.step(old, 'r1', appendEdit('l1'));
    final current = await f.draftReceipt();
    final foreign = await other.draftReceipt();
    expect(current.revision, old.revision);
    expect(await f.change(step), FuelDraftCommitOutcome.staleRevision);
    expect((await f.publisher.changeDraft(f.ticket, step, receipt: foreign)
        as Ok<FuelDraftCommitOutcome>).value, FuelDraftCommitOutcome.staleRevision);
    expect(f.publisher.isCurrentDraftReceipt(f.ticket, current), isTrue);
    expect(await f.change(f.step(current, 'r1', appendEdit('l1'))),
        FuelDraftCommitOutcome.committedCurrent);
  });

  test('fresh projection exposes immutable original and committed working edits only', () async {
    final f = _Fixture();
    await f.startDraft();
    final old = await f.draftReceipt();
    await f.change(f.step(old, 'r1', appendEdit('l1')));
    final r = await f.draftReceipt();
    final view = f.project(r).view!;
    expect(view.revision, r.revision);
    expect(view.original.identity, f.id('s1'));
    expect(view.originalPoints.map((p) => p.id), ['p1', 'p2']);
    expect(view.originalPoints.first.measurement.mv, 9007199254740993);
    expect(view.edits.single.id, FuelLocalEditId('l1'));
    expect(view.edits.single.measurement.liters, 15);
    expect(() => view.originalPoints.clear(), throwsUnsupportedError);
    expect(() => view.edits.clear(), throwsUnsupportedError);
    expect(f.project(old).status, FuelDraftProjectionStatus.denied);
  });

  test('matching observations with renamed labels still require manual review', () async {
    final f = _Fixture();
    await f.startDraft();
    f.source.label = 'Changed display name';
    f.source.groups = ['group-a', 'other'];
    await f.publish('s2', previous: 's1');
    final r = await f.draftReceipt();
    final e = f.review(r).evidence!;
    expect(e.verdict, FuelReviewVerdict.manualReviewRequired);
    expect(e.revision, r.revision);
    expect(e.original.identity, f.id('s1'));
    expect(e.latest.identity, f.id('s2'));
    expect(e.original.coverage, FuelPointCoverage.unverified);
    expect(e.latest.completenessVerified, isFalse);
    expect(e.masterDifferences, isEmpty);
    expect(e.pointDifferences, isEmpty);
  });

  test('review detects independent master and point conflicts without altering draft', () async {
    final f = _Fixture();
    await f.startDraft();
    final initial = await f.draftReceipt();
    await f.change(f.step(initial, 'r1', correctEdit('l1', 'p1')));
    f.source.active = false;
    f.source.capacity = 121.5;
    f.source.groups = ['group-a'];
    f.source.onPoints = (r) => Result.ok(FuelPointsResponse(request: r, points: [
      FuelCandidatePoint(id: 'p1', calibrationId: 'c1', active: true, createdAt: anchor,
        measurement: FuelCandidateMeasurement(mv: 1250.25, liters: 0)),
      FuelCandidatePoint(id: 'p3', calibrationId: 'c1', active: false, createdAt: anchor,
        measurement: FuelCandidateMeasurement(mv: 250, liters: 1)),
    ]));
    await f.publish('s2', previous: 's1');
    final r = await f.draftReceipt();
    final evidence = f.review(r).evidence!;
    expect(evidence.verdict, FuelReviewVerdict.conflictingObservation);
    expect(evidence.masterDifferences, [
      FuelMasterDifference.vehicleActive, FuelMasterDifference.calibrationActive,
      FuelMasterDifference.tankCapacity, FuelMasterDifference.groupMembership,
    ]);
    expect(evidence.pointDifferences.map((p) => p.pointId), ['p1', 'p2', 'p3']);
    expect(evidence.pointDifferences.map((p) => p.kind), [
      FuelPointDifference.changed, FuelPointDifference.removed, FuelPointDifference.added,
    ]);
    expect(() => evidence.pointDifferences.clear(), throwsUnsupportedError);
    expect(f.project(r).view!.edits.single.targetPointId, 'p1');
    expect((await f.draftReceipt()).originalIdentity, f.id('s1'));
    expect((await f.draftReceipt()).revision, r.revision);
  });

  test('old original can be reviewed against fresh latest, but working payload withheld', () async {
    final f = _Fixture(maximumAge: const Duration(seconds: 1));
    await f.startDraft();
    f.clock = () => anchor.add(const Duration(seconds: 2));
    await f.publish('s2', previous: 's1');
    final r = await f.draftReceipt();
    expect(f.project(r).status, FuelDraftProjectionStatus.stale);
    expect(f.project(r).view, isNull);
    final evidence = f.review(r).evidence!;
    expect(evidence.originalFreshness, FuelObservationFreshness.stale);
    expect(evidence.verdict, FuelReviewVerdict.manualReviewRequired);
    f.clock = () => anchor.add(const Duration(seconds: 3));
    expect(f.review(r).status, FuelDraftProjectionStatus.stale);
    expect(f.review(r).evidence, isNull);
  });

  test('failed refresh withholds review of retained observation until same target commit', () async {
    final f = _Fixture();
    await f.startDraft();
    final first = await f.draftReceipt();
    expect(f.review(first).status, FuelDraftProjectionStatus.observed);
    f.source.onPoints = (_) => const Result.error(NetworkFailure());
    expect(await f.run('s2', previous: 's1'), isA<Err<FuelSnapshotPublicationOutcome>>());
    expect(f.review(first).status, FuelDraftProjectionStatus.denied);
    final retained = await f.draftReceipt();
    expect(retained.latestManifest.identity, f.id('s1'));
    expect(f.review(retained).status, FuelDraftProjectionStatus.unavailableObservation);
    expect(f.project(retained).view, isNull);
    expect(await f.change(f.step(retained, 'r1', appendEdit('l1'))),
        FuelDraftCommitOutcome.committedCurrent);
    f.source.onPoints = null;
    await f.publish('s1', selected: f.target(vehicle: 'v2'));
    expect(f.review(await f.draftReceipt()).status, FuelDraftProjectionStatus.unavailableObservation);
    await f.publish('s2', previous: 's1');
    final recovered = await f.draftReceipt();
    expect(f.review(recovered).status, FuelDraftProjectionStatus.observed);
    expect(recovered.editCount, 1);
  });

  test('review samples once and stale receipt cannot expose new evidence after refresh or read', () async {
    final f = _Fixture();
    await f.startDraft();
    final r = await f.draftReceipt();
    var samples = 0;
    f.clock = () { samples++; return anchor.add(const Duration(seconds: 1)); };
    expect(f.review(r).status, FuelDraftProjectionStatus.observed);
    expect(samples, 1);
    await f.read();
    expect(f.review(r).evidence, isNull);
    expect(samples, 1);
    final next = await f.draftReceipt();
    await f.publish('s2', previous: 's1');
    expect(f.project(next).status, FuelDraftProjectionStatus.denied);
  });

  test('review clock rollback blocks admission and withholds evidence', () async {
    final f = _Fixture();
    await f.startDraft();
    final r = await f.draftReceipt();
    f.clock = () => anchor;
    expect(f.review(r).status, FuelDraftProjectionStatus.unknownFreshness);
    expect(f.publisher.admissionFaulted, isTrue);
    expect(f.publisher.reviewRequired, isFalse);
    expect(f.project(r).status, FuelDraftProjectionStatus.denied);
    expect((await f.audit()).activeGeneration, 's1');
  });

  test('reentrant review clock cannot activate or expose revoked evidence', () async {
    final f = _Fixture();
    await f.startDraft();
    final r = await f.draftReceipt();
    f.clock = () {
      expect(f.publisher.activate(f.partition), isNull);
      f.publisher.revoke();
      return anchor.add(const Duration(seconds: 1));
    };
    expect(f.review(r).status, FuelDraftProjectionStatus.denied);
    f.clock = null;
    f.ticket = f.publisher.activate(f.partition)!;
    expect(f.review(await f.draftReceipt()).status, FuelDraftProjectionStatus.observed);
  });

  test('review marks same generation as self observation and carries evaluation time', () async {
    final f = _Fixture();
    await f.startDraft();
    final r = await f.draftReceipt();
    final now = anchor.add(const Duration(seconds: 1));
    f.clock = () => now;
    final result = f.review(r);
    expect(result.status, FuelDraftProjectionStatus.observed);
    expect(result.evaluatedAt, now);
    expect(result.evidence!.distinctGeneration, isFalse);
    expect(result.evidence!.verdict, FuelReviewVerdict.manualReviewRequired);
    expect(f.project(r).view!.evaluatedAt, now);
    await f.publish('s2', previous: 's1');
    final next = await f.draftReceipt();
    expect(f.review(next).evidence!.distinctGeneration, isTrue);
    expect(f.review(r).evaluatedAt, isNull);
  });

  test('mismatched refresh CAS withholds latest observation without losing draft', () async {
    final f = _Fixture();
    await f.startDraft();
    final original = await f.draftReceipt();
    await f.change(f.step(original, 'r1', appendEdit('l1')));
    expect(await f.publish('s2'), FuelSnapshotPublicationOutcome.previousMismatch);
    final retained = await f.draftReceipt();
    expect(retained.revision.revisionId, 'r1');
    expect(retained.editCount, 1);
    expect(f.review(retained).status, FuelDraftProjectionStatus.unavailableObservation);
    expect(f.review(retained).evaluatedAt, isNull);
    expect(f.project(retained).view, isNull);
    expect(await f.publish('s2', previous: 's1'), FuelSnapshotPublicationOutcome.committedCurrent);
    expect(f.review(await f.draftReceipt()).status, FuelDraftProjectionStatus.observed);
  });

  test('fabricated tokens cannot replace current owner-issued receipt', () async {
    final f = _Fixture();
    await f.publish('s1');
    final snapshot = await f.receipt();
    expect((await f.publisher.createDraft(f.ticket, f.creation(), receipt: _FabricatedSnapshotToken())
      as Ok<FuelDraftCommitOutcome>).value, FuelDraftCommitOutcome.invalidIntent);
    expect(f.publisher.isCurrentReceipt(f.ticket, snapshot), isTrue);
    await f.create();
    final r = await f.draftReceipt();
    final step = f.step(r, 'r1', appendEdit('l1'));
    expect((await f.publisher.changeDraft(f.ticket, step, receipt: _FabricatedDraftToken())
      as Ok<FuelDraftCommitOutcome>).value, FuelDraftCommitOutcome.staleRevision);
    expect(f.publisher.isCurrentDraftReceipt(f.ticket, r), isTrue);
    expect(await f.change(step), FuelDraftCommitOutcome.committedCurrent);
  });
}
