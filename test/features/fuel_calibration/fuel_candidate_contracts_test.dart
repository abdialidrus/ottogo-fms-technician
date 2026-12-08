import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/session/domain/profile_entitlement_facts.dart';
import 'package:ottogo_fms_technician/core/session/domain/session_ports.dart';
import 'package:ottogo_fms_technician/core/session/domain/synthetic_entitlement_policy.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_draft.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_limits.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_ports.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_review.dart';
import 'package:ottogo_fms_technician/features/fuel_calibration/domain/fuel_candidate_snapshot.dart';

final anchor = DateTime.utc(2026, 1, 1, 0, 0, 0, 0, 123);

FuelCandidatePartition partition({String org = 'org-a', String group = 'group-a',
  String epoch = 'epoch-a', AccountStoreBinding? binding, AccountStoreIdentity? workspaceOwner}) {
  final selected = binding ?? FuelCandidatePartition.fixtureBinding;
  return FuelCandidatePartition(binding: selected,
    workspace: WorkspaceIdentity(owner: workspaceOwner ?? selected.owner,
      organizationId: org, groupId: group, epoch: epoch));
}

FuelCandidateTarget target({FuelCandidatePartition? scope, String vehicle = 'v1',
  String calibration = 'c1'}) => FuelCandidateTarget(
    partition: scope ?? partition(), vehicleId: vehicle, calibrationId: calibration);

FuelSnapshotIdentity snapshotId({FuelCandidateTarget? selected, String id = 's1'}) =>
    FuelSnapshotIdentity(target: selected ?? target(), generationId: id);

FuelObservationInterval interval({DateTime? from, DateTime? through}) =>
    FuelObservationInterval(from: from ?? anchor, through: through ?? anchor);

FuelSnapshotManifest manifest({FuelSnapshotIdentity? identity, int count = 2,
  FuelObservationInterval? vehicle, FuelObservationInterval? master,
  FuelObservationInterval? points}) => FuelSnapshotManifest(
    identity: identity ?? snapshotId(), pointCount: count,
    vehicleInterval: vehicle ?? interval(), masterInterval: master ?? interval(),
    pointsInterval: points ?? interval());

FuelCandidateVehicle vehicle({String id = 'v1', String org = 'org-a',
  Iterable<String> groups = const ['group-a'], bool active = true}) =>
    FuelCandidateVehicle(id: id, organizationId: org, groupIds: groups, active: active);

FuelCandidateMaster master({String id = 'c1', String vehicleId = 'v1',
  String nested = 'v1', String org = 'org-a', bool active = true,
  bool vehicleActive = true, num capacity = 120, String? plate, String? name}) =>
    FuelCandidateMaster(id: id, vehicleId: vehicleId, nestedVehicleId: nested,
      organizationId: org, active: active, vehicleActive: vehicleActive,
      tankCapacityL: capacity, createdAt: anchor, plateNumber: plate, vehicleName: name);

FuelCandidatePoint point(String id, {String calibration = 'c1', bool active = true,
  num mv = 1250, num liters = 12.5}) => FuelCandidatePoint(
    id: id, calibrationId: calibration, active: active, createdAt: anchor,
    measurement: FuelCandidateMeasurement(mv: mv, liters: liters));

FuelCandidateSnapshot snapshot({FuelSnapshotManifest? evidence,
  FuelCandidateVehicle? selectedVehicle, FuelCandidateMaster? selectedMaster,
  Iterable<FuelCandidatePoint>? points}) => FuelCandidateSnapshot(
    manifest: evidence ?? manifest(), vehicle: selectedVehicle ?? vehicle(),
    master: selectedMaster ?? master(),
    points: points ?? [point('p1'), point('p2', active: false)]);

FuelDraftIdentity draftId({FuelCandidateTarget? selected, String id = 'draft-a'}) =>
    FuelDraftIdentity(target: selected ?? target(), draftId: id);

FuelRevisionIdentity revision(FuelDraftIdentity draft, String id) =>
    FuelRevisionIdentity(draft: draft, revisionId: id);

FuelDraftHistory history({FuelCandidateSnapshot? original}) {
  final baseline = original ?? snapshot();
  final draft = draftId(selected: baseline.identity.target);
  return FuelDraftHistory.start(identity: draft, original: baseline,
    initial: revision(draft, 'r0'));
}

FuelLocalEdit append(String id, {num mv = 1250, num liters = 13}) =>
    FuelLocalEdit.append(id: FuelLocalEditId(id),
      measurement: FuelCandidateMeasurement(mv: mv, liters: liters));

FuelLocalEdit correct(String id, String pointId, {num liters = 13}) =>
    FuelLocalEdit.correction(id: FuelLocalEditId(id), targetPointId: pointId,
      measurement: FuelCandidateMeasurement(mv: 1250, liters: liters));

FuelRevisionStep step(FuelDraftHistory h, String next, FuelLocalChange change) =>
    FuelRevisionStep(expected: h.current.identity, next: revision(h.identity, next),
      change: change);

void main() {
  test('target identity binds account store group epoch vehicle and calibration', () {
    final value = snapshotId();
    expect(value, snapshotId());
    expect(value.hashCode, snapshotId().hashCode);
    final owner = AccountStoreIdentity(environment: StorageEnvironment.development,
      apiBase: FuelCandidatePartition.fixtureBinding.owner.apiBase,
      accountId: 'synthetic-fuel-b');
    final otherBinding = AccountStoreBinding(owner: owner, storeId: StoreId('f' * 32));
    for (final other in [
      snapshotId(id: 's2'),
      snapshotId(selected: target(vehicle: 'v2')),
      snapshotId(selected: target(calibration: 'c2')),
      snapshotId(selected: target(scope: partition(org: 'org-b'))),
      snapshotId(selected: target(scope: partition(group: 'group-b'))),
      snapshotId(selected: target(scope: partition(epoch: 'epoch-b'))),
      snapshotId(selected: target(scope: partition(binding: otherBinding))),
    ]) {
      expect(value, isNot(other));
    }
    expect(value.toString(), 'FuelSnapshotIdentity(redacted)');
  });

  test('fixture binding rejects other origin environment account store and owner', () {
    final binding = FuelCandidatePartition.fixtureBinding;
    for (final owner in [
      AccountStoreIdentity(environment: StorageEnvironment.development,
        apiBase: Uri.parse('https://inventory-fixture.example.invalid/api/'),
        accountId: 'synthetic-inventory-a'),
      AccountStoreIdentity(environment: StorageEnvironment.production,
        apiBase: binding.owner.apiBase, accountId: binding.owner.accountId),
      AccountStoreIdentity(environment: StorageEnvironment.development,
        apiBase: binding.owner.apiBase, accountId: 'real-account'),
    ]) {
      expect(() => partition(binding: AccountStoreBinding(owner: owner,
        storeId: binding.storeId)), throwsArgumentError);
      expect(() => partition(workspaceOwner: owner), throwsArgumentError);
    }
    expect(() => partition(binding: AccountStoreBinding(owner: binding.owner,
      storeId: StoreId('f' * 32))), throwsArgumentError);
  });

  test('exact IDs and bounded lossless UTF8 with nullable empty labels', () {
    for (final bad in ['', '*', '..', 'a/b', 'v\n', 'x' * 129]) {
      expect(() => target(vehicle: bad), throwsArgumentError);
      expect(() => FuelLocalEditId(bad), throwsArgumentError);
    }
    for (final bad in ['x\u0000', '\u0085', 'é' * 513, String.fromCharCode(0xd800)]) {
      expect(() => master(name: bad), throwsArgumentError);
    }
    expect(master(name: 'é' * 512).vehicleName, 'é' * 512);
    expect(master(name: '').vehicleName, '');
    expect(master().vehicleName, isNull);
    expect(FuelLocalEditId('A'), isNot(FuelLocalEditId('a')));
  });

  test('measurement preserves integer mV and finite fractional values without lossy conversion', () {
    const large = 9007199254740993;
    final measurement = FuelCandidateMeasurement(mv: large, liters: -1.25);
    expect(measurement.mv, large);
    expect(measurement.integerMv, isTrue);
    expect(measurement.liters, -1.25);
    final fractional = FuelCandidateMeasurement(mv: 1250.25, liters: 0);
    expect(fractional.integerMv, isFalse);
    expect(fractional.mv, 1250.25);
    expect(fractional.liters, 0);
    expect(() => FuelCandidateMeasurement(mv: 1, liters: large), throwsArgumentError);
    expect(() => master(capacity: large), throwsArgumentError);
    for (final bad in [double.nan, double.infinity, double.negativeInfinity]) {
      expect(() => FuelCandidateMeasurement(mv: bad, liters: 0), throwsArgumentError);
      expect(() => FuelCandidateMeasurement(mv: 0, liters: bad), throwsArgumentError);
    }
    expect(master(capacity: -1).tankCapacityL, -1);
  });

  test('measurement equality distinguishes mV tags and uses semantic signed zero', () {
    final integer = FuelCandidateMeasurement(mv: 1, liters: 0);
    final floating = FuelCandidateMeasurement(mv: 1.0, liters: -0.0);
    expect(integer.sameAs(floating), isFalse);
    expect(FuelCandidateMeasurement(mv: -0.0, liters: -0.0).sameAs(
      FuelCandidateMeasurement(mv: 0.0, liters: 0.0)), isTrue);
    expect(floating.liters.isNegative, isTrue);
  });

  test('vehicle membership bounded unique explicit and defensively copied', () {
    final groups = ['group-a', 'group-b'];
    final selected = vehicle(groups: groups);
    groups.clear();
    expect(selected.groupIds, ['group-a', 'group-b']);
    expect(() => selected.groupIds.clear(), throwsUnsupportedError);
    for (final invalid in <List<String>>[
      [], ['group-a', 'group-a'], List.generate(129, (i) => 'g-$i'),
    ]) {
      expect(() => vehicle(groups: invalid), throwsArgumentError);
    }
  });

  test('manifest requires UTC sequential intervals and bounded observed count', () {
    expect(() => interval(from: anchor.toLocal()), throwsArgumentError);
    expect(() => interval(through: anchor.subtract(const Duration(microseconds: 1))),
      throwsArgumentError);
    expect(() => manifest(master: interval(from: anchor.subtract(
      const Duration(microseconds: 1)))), throwsArgumentError);
    expect(() => manifest(count: 10001), throwsArgumentError);
    expect(() => manifest(count: -1), throwsArgumentError);
    expect(manifest().observedFrom, anchor);
    expect(manifest().coverage, FuelPointCoverage.unverified);
    expect(manifest().completenessVerified, isFalse);
  });

  test('snapshot rejects scope target and active observation contradictions', () {
    expect(() => master(nested: 'other'), throwsArgumentError);
    for (final selected in [vehicle(id: 'other'), vehicle(org: 'other'),
      vehicle(groups: ['other']), vehicle(active: false)]) {
      expect(() => snapshot(selectedVehicle: selected), throwsArgumentError);
    }
    for (final selected in [master(id: 'other'), master(org: 'other'),
      master(vehicleId: 'other', nested: 'other')]) {
      expect(() => snapshot(selectedMaster: selected), throwsArgumentError);
    }
    expect(snapshot(selectedMaster: master(active: false)).master.active, isFalse);
    expect(snapshot(selectedVehicle: vehicle(active: false),
      selectedMaster: master(vehicleActive: false)).vehicle.active, isFalse);
  });

  test('dedicated points validate parent uniqueness count and preserve inactive measurements', () {
    for (final rows in <List<FuelCandidatePoint>>[
      [point('p1')], [point('p1'), point('p1')],
      [point('p1'), point('p2', calibration: 'foreign')],
      [point('p1'), point('p2'), point('p3')],
    ]) {
      expect(() => snapshot(points: rows), throwsArgumentError);
    }
    final rows = [point('p1', mv: -10, liters: -2), point('P1', active: false)];
    final value = snapshot(points: rows);
    rows.clear();
    expect(value.points.keys, ['p1', 'P1']);
    expect(value.points['p1']!.measurement.mv, -10);
    expect(value.points['P1']!.active, isFalse);
    expect(value.points['p1']!.createdAt.microsecondsSinceEpoch, anchor.microsecondsSinceEpoch);
    expect(() => value.points.clear(), throwsUnsupportedError);
    final empty = snapshot(evidence: manifest(count: 0), points: []);
    expect(empty.isEmpty, isTrue);
    expect(empty.manifest.completenessVerified, isFalse);
  });

  test('snapshot observed point cap and immutable original generation', () {
    final points = Iterable.generate(FuelCandidateLimits.maxPoints, (i) => point('p-$i'));
    final value = snapshot(evidence: manifest(count: FuelCandidateLimits.maxPoints),
      points: points);
    expect(value.points.length, FuelCandidateLimits.maxPoints);
    expect(value.logicalBytes, lessThanOrEqualTo(FuelCandidateLimits.maxSnapshotBytes));
    expect(() => snapshot(evidence: manifest(count: FuelCandidateLimits.maxPoints),
      points: Iterable.generate(FuelCandidateLimits.maxPoints + 1, (i) => point('p-$i'))),
      throwsArgumentError);
  });

  test('draft start requires exact original and active vehicle and calibration', () {
    final original = snapshot();
    final draft = draftId(selected: target(vehicle: 'foreign'));
    expect(() => FuelDraftHistory.start(identity: draft, original: original,
      initial: revision(draft, 'r0')), throwsArgumentError);
    expect(() => history(original: snapshot(selectedMaster: master(active: false))),
      throwsArgumentError);
    expect(() => history(original: snapshot(selectedVehicle: vehicle(active: false),
      selectedMaster: master(vehicleActive: false))), throwsArgumentError);
    final h = history(original: original);
    expect(h.original, same(original));
    expect(h.current.edits, isEmpty);
    expect(h.current.usedIds, isEmpty);
    expect(h.current.predecessor, isNull);
    expect(h.current.originalIdentity, original.identity);
  });

  test('local revision append correct update discard preserves original and prior revisions', () {
    final h0 = history();
    final h1 = h0.apply(step(h0, 'r1', FuelUpsertEdit(append('p1'))));
    final h2 = h1.apply(step(h1, 'r2', FuelUpsertEdit(correct('l2', 'p1'))));
    final h3 = h2.apply(step(h2, 'r3', FuelUpsertEdit(correct('l2', 'p1', liters: 14))));
    final h4 = h3.apply(step(h3, 'r4', FuelDiscardEdit(FuelLocalEditId('l2'))));
    expect(h4.original, same(h0.original));
    expect(h4.original.points['p1']!.measurement.liters, 12.5);
    expect(h0.current.edits, isEmpty);
    expect(h2.current.edits[FuelLocalEditId('l2')]!.measurement.liters, 13);
    expect(h3.current.edits[FuelLocalEditId('l2')]!.measurement.liters, 14);
    expect(h4.current.edits.keys, [FuelLocalEditId('p1')]);
    expect(h4.current.edits.values.single.kind, FuelLocalEditKind.append);
    expect(h4.current.usedIds[FuelLocalEditId('l2')]!.retired, isTrue);
    expect(h4.current.predecessor, h3.current.identity);
    expect(h4.revisions, hasLength(5));
    expect(() => h4.revisions.clear(), throwsUnsupportedError);
    expect(() => h4.current.edits.clear(), throwsUnsupportedError);
    expect(() => h4.current.usedIds.clear(), throwsUnsupportedError);
  });

  test('retargeting and discarded local ID reuse rejected; new correction ID allowed', () {
    final h0 = history();
    final h1 = h0.apply(step(h0, 'r1', FuelUpsertEdit(correct('l1', 'p1'))));
    expect(() => h1.apply(step(h1, 'bad', FuelUpsertEdit(append('l1')))),
      throwsArgumentError);
    expect(() => h1.apply(step(h1, 'bad', FuelUpsertEdit(correct('l2', 'p1')))),
      throwsArgumentError);
    final h2 = h1.apply(step(h1, 'r2', FuelDiscardEdit(FuelLocalEditId('l1'))));
    expect(() => h2.apply(step(h2, 'bad', FuelUpsertEdit(correct('l1', 'p1')))),
      throwsArgumentError);
    expect(() => h2.apply(step(h2, 'bad', FuelUpsertEdit(append('l1')))),
      throwsArgumentError);
    final h3 = h2.apply(step(h2, 'r3', FuelUpsertEdit(correct('l2', 'p1'))));
    expect(h3.current.usedIds[FuelLocalEditId('l1')]!.retired, isTrue);
    expect(h3.current.edits[FuelLocalEditId('l2')]!.targetPointId, 'p1');
  });

  test('inactive or missing target and discard of backend-only ID rejected', () {
    final h = history();
    for (final id in ['p2', 'missing']) {
      expect(() => h.apply(step(h, 'r1', FuelUpsertEdit(correct('local', id)))),
        throwsArgumentError);
    }
    expect(() => h.apply(step(h, 'r1', FuelDiscardEdit(FuelLocalEditId('p1')))),
      throwsArgumentError);
  });

  test('revision rejects stale predecessor cross-draft and historical ID replay', () {
    final h0 = history();
    final change = FuelUpsertEdit(append('l1'));
    final first = step(h0, 'r1', change);
    final h1 = h0.apply(first);
    expect(() => h1.apply(first), throwsArgumentError);
    expect(() => h1.apply(step(h1, 'r0', change)), throwsArgumentError);
    expect(() => FuelRevisionStep(expected: h1.current.identity,
      next: revision(draftId(id: 'foreign'), 'r2'), change: change), throwsArgumentError);
    expect(() => FuelRevisionStep(expected: h1.current.identity,
      next: h1.current.identity, change: change), throwsArgumentError);
  });

  test('ordered replay reconstructs all edits and ledger without accepting stale chain', () {
    final h0 = history();
    final first = step(h0, 'r1', FuelUpsertEdit(append('l1')));
    final h1 = h0.apply(first);
    final second = step(h1, 'r2', FuelDiscardEdit(FuelLocalEditId('l1')));
    final h2 = h1.apply(second);
    final third = step(h2, 'r3', FuelUpsertEdit(correct('l2', 'p1')));
    final expected = h2.apply(third);
    final replay = FuelDraftHistory.replay(identity: h0.identity, original: h0.original,
      initial: h0.current.identity, steps: [first, second, third]);
    expect(replay.current.identity, expected.current.identity);
    expect(replay.current.originalIdentity, expected.current.originalIdentity);
    expect(replay.current.edits[FuelLocalEditId('l2')]!.measurement.sameAs(
      expected.current.edits[FuelLocalEditId('l2')]!.measurement), isTrue);
    expect(replay.current.usedIds[FuelLocalEditId('l1')]!.retired, isTrue);
    expect(replay.logicalBytes, expected.logicalBytes);
    expect(() => FuelDraftHistory.replay(identity: h0.identity, original: h0.original,
      initial: h0.current.identity, steps: [second, first]), throwsArgumentError);
  });

  test('revision history cap fails closed without pruning or modifying current state', () {
    var h = history();
    for (var i = 1; i < FuelCandidateLimits.maxRevisions; i++) {
      h = h.apply(step(h, 'r$i', FuelUpsertEdit(append('l1', liters: i))));
    }
    expect(h.revisions.length, FuelCandidateLimits.maxRevisions);
    expect(h.current.usedIds, hasLength(1));
    final before = h.current;
    expect(() => h.apply(step(h, 'overflow', FuelUpsertEdit(append('l2')))),
      throwsArgumentError);
    expect(h.current, same(before));
    expect(h.revisions.first.edits, isEmpty);
    expect(h.logicalBytes, lessThanOrEqualTo(FuelCandidateLimits.maxHistoryBytes));
  });

  test('publication and draft creation requests enforce exact target preconditions', () {
    final next = snapshotId(id: 's2');
    expect(FuelSnapshotPublicationRequest(next: next, expectedPrevious: null).next, next);
    expect(FuelSnapshotPublicationRequest(next: next, expectedPrevious: snapshotId())
      .expectedPrevious, snapshotId());
    expect(() => FuelSnapshotPublicationRequest(next: next, expectedPrevious: next),
      throwsArgumentError);
    expect(() => FuelSnapshotPublicationRequest(next: next,
      expectedPrevious: snapshotId(selected: target(vehicle: 'other'))), throwsArgumentError);
    final draft = draftId();
    expect(FuelDraftCreationRequest(original: next, initial: revision(draft, 'r0')).original, next);
    expect(() => FuelDraftCreationRequest(original: next,
      initial: revision(draftId(selected: target(calibration: 'other')), 'r0')),
      throwsArgumentError);
  });

  test('review comparison detects numeric tag, timestamp and active changes independently', () {
    final h = history();
    final next = snapshot(evidence: manifest(identity: snapshotId(id: 's2')),
      selectedMaster: FuelCandidateMaster(id: 'c1', vehicleId: 'v1', nestedVehicleId: 'v1',
        organizationId: 'org-a', active: true, vehicleActive: true, tankCapacityL: 120,
        createdAt: anchor.add(const Duration(microseconds: 1))),
      points: [
        point('p1', mv: 1250.0),
        FuelCandidatePoint(id: 'p2', calibrationId: 'c1', active: true,
          createdAt: anchor.add(const Duration(microseconds: 1)),
          measurement: FuelCandidateMeasurement(mv: 1250, liters: 12.5)),
      ]);
    final evidence = FuelDraftReviewEvidence.compare(h, next,
      originalFreshness: FuelObservationFreshness.stale);
    expect(evidence.masterDifferences, [FuelMasterDifference.createdAt]);
    expect(evidence.pointDifferences.map((p) => p.pointId), ['p1', 'p2']);
    expect(evidence.pointDifferences.map((p) => p.kind),
      everyElement(FuelPointDifference.changed));
    expect(evidence.verdict, FuelReviewVerdict.conflictingObservation);
    expect(h.original.points['p2']!.active, isFalse);
  });

  test('review rejects cross-epoch comparison despite identical record IDs', () {
    final h = history();
    final next = snapshot(evidence: manifest(identity: snapshotId(
      selected: target(scope: partition(epoch: 'epoch-b')), id: 's2')));
    expect(() => FuelDraftReviewEvidence.compare(h, next,
      originalFreshness: FuelObservationFreshness.freshCandidate), throwsArgumentError);
  });

  test('freshness policy requires explicit positive age, UTC and oldest observation', () {
    final evidence = manifest(points: interval(through: anchor.add(const Duration(seconds: 1))));
    FuelObservationFreshness at(DateTime now, Duration? maximumAge) =>
      FuelObservationFreshnessPolicy.evaluate(evidence, now: now, maximumAge: maximumAge);
    const age = Duration(seconds: 2);
    expect(at(anchor, age), FuelObservationFreshness.unknown);
    expect(at(anchor.add(const Duration(seconds: 1)).toLocal(), age),
      FuelObservationFreshness.unknown);
    expect(at(anchor.add(const Duration(seconds: 1)), null), FuelObservationFreshness.unknown);
    expect(at(anchor.add(const Duration(seconds: 1)), Duration.zero), FuelObservationFreshness.unknown);
    expect(at(anchor.add(const Duration(seconds: 1)), age), FuelObservationFreshness.freshCandidate);
    expect(at(anchor.add(age), age), FuelObservationFreshness.stale);
  });

  test('fuel fixture profile cannot grant operational or synthetic session operations', () {
    final workspace = partition().workspace;
    final facts = ProfileEntitlementFacts(
      owner: workspace.owner, accountActive: true, firstLogin: false,
      organizationId: workspace.organizationId, nestedOrganizationId: workspace.organizationId,
      organizationActive: true, userType: 'SYNTHETIC_TECHNICIAN', orgRole: 'fixture',
      modules: const [
        ProfileModuleFact(key: 'fixture.vehicle.read', active: true, granted: true,
          packageKey: 'fixture.inventory', action: 'read'),
        ProfileModuleFact(key: 'fixture.gps.read', active: true, granted: true,
          packageKey: 'fixture.inventory', action: 'read'),
        ProfileModuleFact(key: 'fixture.fuel.read', active: true, granted: true,
          packageKey: 'fixture.fuel', action: 'read'),
        ProfileModuleFact(key: 'fixture.fuel.append', active: true, granted: true,
          packageKey: 'fixture.fuel', action: 'write'),
      ],
      groups: [
        ProfileGroupFact(id: workspace.groupId, organizationId: workspace.organizationId, active: true),
      ],
    );
    for (final operation in TechnicianOperation.values) {
      expect(OperationalEntitlementPolicy.evaluate(facts, workspace, operation),
        EntitlementDecision.denied);
      expect(SyntheticEntitlementPolicy.evaluate(facts, workspace, operation),
        EntitlementDecision.denied);
    }
    expect(OfflineAdmissionPolicy.evaluate(), OfflineAdmission.disabled);
  });
}
