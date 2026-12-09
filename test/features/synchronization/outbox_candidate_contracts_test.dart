import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/features/synchronization/domain/outbox_candidate_identity.dart';
import 'package:ottogo_fms_technician/features/synchronization/domain/outbox_candidate_intents.dart';
import 'package:ottogo_fms_technician/features/synchronization/domain/outbox_candidate_plan.dart';
import 'package:ottogo_fms_technician/features/synchronization/domain/outbox_candidate_sources.dart';

final at = DateTime.utc(2026, 1, 1);
OutboxCandidatePartition partition({String org = 'org-a', String group = 'group-a',
    String epoch = 'epoch-a', AccountStoreBinding? binding}) {
  final b = binding ?? OutboxCandidatePartition.fixtureBinding;
  return OutboxCandidatePartition(binding: b, workspace: WorkspaceIdentity(
    owner: b.owner, organizationId: org, groupId: group, epoch: epoch));
}
OutboxObservationWindow window() => OutboxObservationWindow(from: at, through: at);

OutboxVehicleObservation vehicle(String key, {String? sourceId,
    OutboxCandidatePartition? scope, OutboxAssignmentBaseline? assignment,
    num? hm = 12, DateTime? capturedAt, bool active = true}) => OutboxVehicleObservation(
  partition: scope ?? partition(), id: OutboxSourceId(sourceId ?? 'vehicle-$key'),
  generationId: 'vehicle-generation', window: window(), capturedAt: capturedAt ?? at,
  vehicle: OutboxVehicleId(key), assignment: assignment ?? const OutboxAssignmentBaseline.absent(),
  meter: OutboxMeterBaseline(hourMeter: hm), active: active);

OutboxGpsObservation gps(String key, {OutboxCandidatePartition? scope,
    DateTime? capturedAt, bool active = true}) => OutboxGpsObservation(
  partition: scope ?? partition(), id: OutboxSourceId('gps-$key'),
  generationId: 'gps-generation', window: window(), capturedAt: capturedAt ?? at,
  gps: OutboxGpsId(key), active: active);

OutboxFuelMeasurement measurement({num mv = 100, num liters = 2}) =>
    OutboxFuelMeasurement(mv: mv, liters: liters);
OutboxFuelEdit append(String id, {num mv = 100, num liters = 2}) =>
    OutboxFuelEdit.append(id: OutboxFuelEditId(id), measurement: measurement(mv: mv, liters: liters));
OutboxFuelEdit correction(String id, String point, {bool active = true}) =>
    OutboxFuelEdit.correction(id: OutboxFuelEditId(id), target: OutboxPointId(point),
      baseline: measurement(), measurement: measurement(mv: 101, liters: 3),
      observedActive: active);
OutboxFuelObservation fuel({String key = 'fuel-a', String vehicleKey = 'fuel-vehicle',
    OutboxCandidatePartition? scope, bool active = true, bool vehicleActive = true,
    String draft = 'draft-a', String revision = 'r1', Iterable<OutboxFuelEdit>? edits}) =>
    OutboxFuelObservation(partition: scope ?? partition(), id: OutboxSourceId(key),
      generationId: 'fuel-generation', window: window(), capturedAt: at,
      vehicle: OutboxVehicleId(vehicleKey), calibration: OutboxCalibrationId(key),
      draftId: draft, revisionId: revision, active: active, vehicleActive: vehicleActive,
      tankCapacityL: 100, edits: edits ?? [append('new-b'), append('new-a'), correction('edit', 'point')]);

OutboxTerminalAnchor anchor(Iterable<OutboxSourceObservation> sources, {
    String work = 'work-a', String revision = 'done', String marker = 'marker',
    String prior = 'draft', int ordinal = 1, OutboxCandidatePartition? scope,
    DateTime? completedAt}) => OutboxTerminalAnchor(
  identity: OutboxTerminalId(work: OutboxWorkId(partition: scope ?? partition(), value: work),
    revisionId: revision, markerId: marker),
  reviewedRevisionId: prior, ordinal: ordinal, completedAt: completedAt ?? at, sources: sources);
OutboxPlanRevisionId planId({String value = 'plan-a', String revision = 'r0',
    OutboxCandidatePartition? scope}) => OutboxPlanRevisionId(
      plan: OutboxPlanId(partition: scope ?? partition(), value: value), value: revision);
OutboxOperationId opId(String value, {OutboxCandidatePartition? scope}) =>
    OutboxOperationId(partition: scope ?? partition(), value: value);

OutboxHourmeterCalibration hm(OutboxVehicleObservation source, {num value = 20,
    DateTime? recordedAt, DateTime? measuredAt}) => OutboxHourmeterCalibration(
      recordedAt: recordedAt ?? at, observed: source, value: value, measuredAt: measuredAt ?? at);

OutboxCandidateOperation op(OutboxTerminalAnchor a, OutboxPlanRevisionId p,
    String id, int ordinal, OutboxIntent intent) => OutboxCandidateOperation(
      identity: opId(id, scope: p.plan.partition), planRevision: p, anchor: a.identity,
      ordinal: ordinal, intent: intent);

OutboxDependency edge(String from, String to, {OutboxCandidatePartition? scope}) =>
    OutboxDependency(prerequisite: opId(from, scope: scope), dependent: opId(to, scope: scope),
      condition: OutboxDependencyCondition.attributedAcknowledgementAndRevalidation);

OutboxCandidatePlan plan(OutboxTerminalAnchor a, OutboxPlanRevisionId p,
    Iterable<OutboxCandidateOperation> operations, {Iterable<OutboxDependency> edges = const [],
    DateTime? recordedAt}) => OutboxCandidatePlan(identity: p, anchor: a,
      recordedAt: recordedAt ?? at, operations: operations, dependencies: edges);

OutboxCandidatePlan single(String target, {String work = 'work-a', String planKey = 'plan-a',
    String operation = 'op-a', OutboxCandidatePartition? scope}) {
  final source = vehicle(target, scope: scope);
  final a = anchor([source], work: work, scope: scope);
  final p = planId(value: planKey, scope: scope);
  return plan(a, p, [op(a, p, operation, 0, hm(source))]);
}

void main() {
  test('exact fixture scope and typed identity namespaces', () {
    expect(opId('x'), opId('x'));
    expect(opId('x').hashCode, opId('x').hashCode);
    expect(opId('x'), isNot(opId('X')));
    for (final other in [partition(org: 'org-b'), partition(group: 'group-b'),
      partition(epoch: 'epoch-b')]) {
      expect(opId('x'), isNot(opId('x', scope: other)));
    }
    expect(OutboxVehicleId('x'), isNot(OutboxGpsId('x')));
    expect(OutboxPointId('x'), isNot(OutboxFuelEditId('x')));
    expect(opId('x'), isNot(OutboxPlanId(partition: partition(), value: 'x')));
    expect(opId('x').toString(), 'OutboxScopedId(redacted)');
  });

  test('foreign origin environment and store binding rejected', () {
    final b = OutboxCandidatePartition.fixtureBinding;
    for (final owner in [
      AccountStoreIdentity(environment: StorageEnvironment.development,
        apiBase: Uri.parse('https://work-fixture.example.invalid/api/'), accountId: b.owner.accountId),
      AccountStoreIdentity(environment: StorageEnvironment.production,
        apiBase: b.owner.apiBase, accountId: b.owner.accountId),
    ]) {
      expect(() => partition(binding: AccountStoreBinding(owner: owner, storeId: b.storeId)),
        throwsArgumentError);
    }
    expect(() => partition(binding: AccountStoreBinding(owner: b.owner, storeId: StoreId('a' * 32))),
      throwsArgumentError);
  });

  test('bounded identifiers text encoding UTC and numeric tag', () {
    for (final invalid in ['', '.', '..', 'a/b', 'a\n', 'x' * 129]) {
      expect(() => opId(invalid), throwsArgumentError);
    }
    expect(OutboxCandidateLimits.text('  1,\n\t'), '  1,\n\t');
    expect(OutboxCandidateLimits.text('é' * 2048), 'é' * 2048);
    for (final invalid in ['é' * 2049, '\u0000', '\u0085', String.fromCharCode(0xd800)]) {
      expect(() => OutboxCandidateLimits.text(invalid), throwsArgumentError);
    }
    expect(() => OutboxCandidateLimits.utc(DateTime(2026)), throwsArgumentError);
    for (final value in [double.nan, double.infinity, -1]) {
      expect(() => OutboxCandidateLimits.measurement(value), throwsArgumentError);
    }
    expect(OutboxCandidateLimits.measurement(9007199254740993), isA<int>());
    expect(outboxScalarEquals(12, 12.0), isFalse);
    expect(outboxScalarEquals(9007199254740993, 9007199254740992), isFalse);
  });

  test('anchor exact marker chronology source binding and immutability', () {
    final source = vehicle('a');
    final input = <OutboxSourceObservation>[source];
    final a = anchor(input);
    input.clear();
    expect(a.sources.values.single, same(source));
    expect(() => a.sources.clear(), throwsUnsupportedError);
    expect(a.matches(anchor([vehicle('a')])), isTrue);
    expect(a.matches(anchor([vehicle('a')], marker: 'different')), isFalse);
    expect(a.matches(anchor([vehicle('a', hm: 12.0)])), isFalse);
    for (final build in <OutboxTerminalAnchor Function()>[
      () => anchor([source, vehicle('a')]),
      () => anchor([vehicle('a', scope: partition(epoch: 'other'))]),
      () => anchor([vehicle('a', capturedAt: at.add(const Duration(seconds: 1)))]),
      () => anchor([source], prior: 'done'),
      () => anchor([source], ordinal: 0),
      () => anchor(List.generate(65, (i) => vehicle('v$i'))),
    ]) {
      expect(build, throwsArgumentError);
    }
  });

  test('source observation interval and capture are ordered', () {
    expect(() => OutboxObservationWindow(from: at,
      through: at.subtract(const Duration(seconds: 1))), throwsArgumentError);
    expect(() => vehicle('a', capturedAt: at.subtract(const Duration(seconds: 1))),
      throwsArgumentError);
    expect(() => hm(vehicle('a'), measuredAt: at.add(const Duration(seconds: 1))), throwsArgumentError);
    expect(() => hm(vehicle('a'), recordedAt: at.subtract(const Duration(seconds: 1))), throwsArgumentError);
  });

  test('all eight closed intent variants remain blocked without wire payload', () {
    final absent = vehicle('v1');
    final device = gps('g1');
    final assigned = vehicle('v2', assignment: OutboxAssignmentBaseline.assigned(device.gps));
    final observedFuel = fuel();
    final intents = <OutboxIntent>[
      OutboxMeterUpdate(recordedAt: at, observed: absent, hourMeter: 12,
        odometerBaseKm: 1, hourMeterBase: 2, currentOdometerKm: 3,
        source: OutboxMeterSource.fixtureManual),
      hm(absent),
      OutboxOdometerCalibration(recordedAt: at, observed: absent, value: 9, measuredAt: at),
      OutboxAttachDevice(recordedAt: at, observed: absent, proposed: device),
      OutboxDetachDevice(recordedAt: at, observed: assigned, expected: device),
      OutboxOdometerSync(recordedAt: at, observed: assigned, expected: device),
      OutboxFuelPointAppend(recordedAt: at, observed: observedFuel, selected: [OutboxFuelEditId('new-a')]),
      OutboxFuelPointCorrection(recordedAt: at, observed: observedFuel, selected: OutboxFuelEditId('edit')),
    ];
    expect(intents.map((e) => e.kind), OutboxOperationKind.values);
    for (final intent in intents) {
      expect(intent.dispatchEnabled, isFalse);
      expect(intent.sources.every((s) => !s.operationallyVerified), isTrue);
      expect(intent.resources, isNotEmpty);
      expect(intent.toString(), 'OutboxIntent(redacted)');
    }
  });

  test('explicit unknown assignment is distinct from absence and reserves wildcard', () {
    final unknown = vehicle('a', assignment: const OutboxAssignmentBaseline.unknown());
    final absent = vehicle('a');
    expect(unknown.matches(absent), isFalse);
    final device = gps('d');
    final intent = OutboxAttachDevice(recordedAt: at, observed: unknown, proposed: device);
    expect(intent.resources, contains(const OutboxResource.anyGps()));
    expect(intent.resources, contains(OutboxResource.gps(device.gps)));
    expect(const OutboxResource.anyGps().overlaps(OutboxResource.gps(OutboxGpsId('other'))), isTrue);
    expect(hm(absent).resources, isNot(contains(const OutboxResource.anyGps())));
    expect(device.eligibilityVerified, isFalse);
  });

  test('attach cannot become replacement and detach/sync cannot substitute target', () {
    final device = gps('g1'), other = gps('g2');
    final assigned = vehicle('v', assignment: OutboxAssignmentBaseline.assigned(device.gps));
    final absent = vehicle('v');
    expect(() => OutboxAttachDevice(recordedAt: at, observed: assigned, proposed: other),
      throwsArgumentError);
    expect(() => OutboxDetachDevice(recordedAt: at, observed: absent, expected: device),
      throwsArgumentError);
    expect(() => OutboxOdometerSync(recordedAt: at, observed: assigned, expected: other),
      throwsArgumentError);
    expect(() => OutboxAttachDevice(recordedAt: at, observed: absent,
      proposed: gps('g1', scope: partition(epoch: 'other'))), throwsArgumentError);
    expect(() => OutboxAttachDevice(recordedAt: at, observed: absent,
      proposed: gps('g1', active: false)), throwsArgumentError);
    expect(() => OutboxAttachDevice(recordedAt: at, observed: absent,
      proposed: gps('g1', capturedAt: at.add(const Duration(seconds: 1)))), throwsArgumentError);
  });

  test('meter proposal explicit fields and numeric tags preserved', () {
    final v = vehicle('a', hm: null);
    final m = OutboxMeterUpdate(recordedAt: at, observed: v, hourMeter: 9007199254740993,
      odometerBaseKm: 1.25, hourMeterBase: 0, currentOdometerKm: 2.0,
      source: OutboxMeterSource.fixtureManual);
    expect(m.observed.meter.hourMeter, isNull);
    expect(m.hourMeter, 9007199254740993);
    expect(m.hourMeter, isA<int>());
    expect(m.currentOdometerKm, isA<double>());
    expect(hm(vehicle('a'), value: 20).matches(hm(vehicle('a'), value: 20.0)), isFalse);
    expect(() => hm(vehicle('a', active: false)), throwsArgumentError);
  });

  test('fuel edit namespaces original baseline and selection preserved', () {
    final f = fuel();
    final selected = [OutboxFuelEditId('new-b'), OutboxFuelEditId('new-a')];
    final a = OutboxFuelPointAppend(recordedAt: at, observed: f, selected: selected);
    selected.clear();
    expect(a.selected.map((id) => id.value), ['new-a', 'new-b']);
    expect(() => a.selected.clear(), throwsUnsupportedError);
    expect(() => f.edits.clear(), throwsUnsupportedError);
    final c = OutboxFuelPointCorrection(recordedAt: at, observed: f, selected: OutboxFuelEditId('edit'));
    expect(c.point, OutboxPointId('point'));
    expect(c.observed.edits[c.selected]!.original!.mv, 100);
    expect(c.observed.coverageVerified, isFalse);
    expect(f.matches(fuel(edits: [correction('edit', 'point'), append('new-a'), append('new-b')])), isTrue);
    expect(f.matches(fuel(revision: 'r2')), isFalse);
    expect(f.matches(fuel(edits: [append('new-a', mv: 100.0), append('new-b'), correction('edit', 'point')])),
      isFalse);
  });

  test('fuel selections reject empty duplicates wrong kind missing and inactive', () {
    final f = fuel();
    for (final selection in <List<OutboxFuelEditId>>[
      [], [OutboxFuelEditId('new-a'), OutboxFuelEditId('new-a')],
      [OutboxFuelEditId('edit')], [OutboxFuelEditId('missing')],
    ]) {
      expect(() => OutboxFuelPointAppend(recordedAt: at, observed: f, selected: selection),
        throwsArgumentError);
    }
    expect(() => OutboxFuelPointCorrection(recordedAt: at, observed: f, selected: OutboxFuelEditId('new-a')),
      throwsArgumentError);
    expect(() => correction('x', 'p', active: false), throwsArgumentError);
    expect(() => fuel(edits: [correction('x', 'p'), correction('y', 'p')]), throwsArgumentError);
    expect(() => fuel(edits: [append('x'), append('x')]), throwsArgumentError);
    expect(() => fuel(edits: List.generate(33, (i) => append('e$i'))), throwsArgumentError);
    for (final source in [fuel(active: false), fuel(vehicleActive: false)]) {
      expect(() => OutboxFuelPointAppend(recordedAt: at, observed: source,
        selected: [OutboxFuelEditId('new-a')]), throwsArgumentError);
    }
  });

  test('exact anchor source semantics not just matching source ID', () {
    final v = vehicle('v');
    final a = anchor([v]), p = planId();
    final changed = vehicle('v', hm: 12.0);
    expect(() => plan(a, p, [op(a, p, 'x', 0, hm(changed))]), throwsArgumentError);
    expect(() => plan(a, p, [op(a, p, 'x', 0, hm(vehicle('missing')))]), throwsArgumentError);
    final equivalent = plan(a, p, [op(a, p, 'x', 0, hm(vehicle('v')))]);
    expect(equivalent.operations.single.state, OutboxCandidateState.blocked);
    expect(equivalent.dispatchEnabled, isFalse);
  });

  test('plan rejects mismatched scope anchor plan revision and ordinal', () {
    final v = vehicle('v');
    final a = anchor([v]), p = planId();
    expect(() => op(a, planId(scope: partition(epoch: 'other')), 'x', 0, hm(v)), throwsArgumentError);
    expect(() => op(a, p, 'x', -1, hm(v)), throwsArgumentError);
    expect(() => op(a, p, 'x', 32, hm(v)), throwsArgumentError);
    expect(() => plan(a, p, [op(a, p, 'x', 1, hm(v))]), throwsArgumentError);
    expect(() => plan(a, p, [op(a, planId(revision: 'r1'), 'x', 0, hm(v))]), throwsArgumentError);
    expect(() => plan(a, p, [op(anchor([v], marker: 'other'), p, 'x', 0, hm(v))]), throwsArgumentError);
    expect(() => plan(a, p, [], edges: []), throwsArgumentError);
  });

  test('plan time and operation IDs/ordinals must be exact', () {
    final v = vehicle('v'), w = vehicle('w');
    final a = anchor([v, w]), p = planId();
    final first = op(a, p, 'x', 0, hm(v));
    expect(() => plan(a, p, [first, op(a, p, 'x', 1, hm(w))]), throwsArgumentError);
    expect(() => plan(a, p, [first, op(a, p, 'y', 0, hm(w))]), throwsArgumentError);
    expect(() => plan(a, p, [first], recordedAt: at.subtract(const Duration(seconds: 1))),
      throwsArgumentError);
    expect(() => plan(a, p, [op(a, p, 'x', 0,
      hm(v, recordedAt: at.add(const Duration(seconds: 1))))]), throwsArgumentError);
  });

  test('DAG canonical ordinal order independent of stable topological order', () {
    final aSource = vehicle('a'), bSource = vehicle('b'), cSource = vehicle('c');
    final a = anchor([aSource, bSource, cSource]), p = planId();
    final ops = [op(a, p, 'z', 0, hm(aSource)), op(a, p, 'b', 1, hm(bSource)),
      op(a, p, 'a', 2, hm(cSource))];
    final dependencies = [edge('z', 'a')];
    final first = plan(a, p, ops.reversed, edges: dependencies);
    final second = plan(a, p, ops, edges: dependencies.reversed);
    expect(first.operations.map((e) => e.identity.value), ['z', 'b', 'a']);
    expect(first.topologicalOrder.map((e) => e.value), ['b', 'z', 'a']);
    expect(first.matches(second), isTrue);
    expect(first.matches(plan(a, p, ops)), isFalse);
    ops.clear();
    dependencies.clear();
    expect(first.operations, hasLength(3));
    expect(first.dependencies, hasLength(1));
    expect(() => first.topologicalOrder.clear(), throwsUnsupportedError);
  });

  test('DAG rejects self edge duplicate missing cross-scope and cycle', () {
    final x = vehicle('x'), y = vehicle('y'), z = vehicle('z');
    final a = anchor([x, y, z]), p = planId();
    final ops = [op(a, p, 'x', 0, hm(x)), op(a, p, 'y', 1, hm(y)), op(a, p, 'z', 2, hm(z))];
    expect(() => edge('x', 'x'), throwsArgumentError);
    expect(() => OutboxDependency(prerequisite: opId('x'),
      dependent: opId('y', scope: partition(epoch: 'other')),
      condition: OutboxDependencyCondition.attributedAcknowledgementAndRevalidation), throwsArgumentError);
    for (final edges in [
      [edge('x', 'missing')], [edge('x', 'y'), edge('x', 'y')],
      [edge('x', 'y'), edge('y', 'z'), edge('z', 'x')],
      [edge('x', 'y', scope: partition(epoch: 'other'))],
    ]) {
      expect(() => plan(a, p, ops, edges: edges), throwsArgumentError);
    }
  });

  test('bounded operation and edge graph limits', () {
    final sources = List.generate(33, (i) => vehicle('v$i'));
    final a = anchor(sources), p = planId();
    final ops = [for (var i = 0; i < 32; i++) op(a, p, 'o$i', i, hm(sources[i]))];
    expect(plan(a, p, ops).operations, hasLength(32));
    expect(() => op(a, p, 'overflow', 32, hm(sources.last)), throwsArgumentError);
    final edges = <OutboxDependency>[
      for (var i = 0; i < 12; i++)
        for (var j = i + 1; j < 12; j++) edge('o$i', 'o$j'),
    ];
    expect(edges, hasLength(66));
    expect(plan(a, p, ops, edges: edges.take(64)).dependencies, hasLength(64));
    expect(() => plan(a, p, ops, edges: edges), throwsArgumentError);
  });

  test('same vehicle and shared GPS conflicts reject even with explicit ordering', () {
    final v = vehicle('v');
    final g = gps('g');
    final other = vehicle('other', assignment: OutboxAssignmentBaseline.assigned(g.gps));
    final a = anchor([v, g, other]), p = planId();
    final attach = op(a, p, 'attach', 0, OutboxAttachDevice(recordedAt: at, observed: v, proposed: g));
    final sameVehicle = op(a, p, 'meter', 1, hm(v));
    final sameGps = op(a, p, 'detach', 1, OutboxDetachDevice(recordedAt: at, observed: other, expected: g));
    for (final candidate in [sameVehicle, sameGps]) {
      expect(() => plan(a, p, [attach, candidate]), throwsArgumentError);
      expect(() => plan(a, p, [attach, candidate], edges: [edge('attach', candidate.identity.value)]),
        throwsArgumentError);
    }
  });

  test('unknown assignment wildcard and calibration target hold are conservative', () {
    final unknown = vehicle('v', assignment: const OutboxAssignmentBaseline.unknown());
    final g = gps('g');
    final other = vehicle('other');
    final f = fuel(vehicleKey: 'v');
    final a = anchor([unknown, g, other, f]), p = planId();
    final meter = op(a, p, 'meter', 0, hm(unknown));
    final attach = op(a, p, 'attach', 1, OutboxAttachDevice(recordedAt: at, observed: other, proposed: g));
    final point = op(a, p, 'fuel', 1,
      OutboxFuelPointCorrection(recordedAt: at, observed: f, selected: OutboxFuelEditId('edit')));
    expect(outboxTargetsOverlap(meter, attach), isTrue);
    expect(outboxTargetsOverlap(meter, point), isTrue);
    expect(() => plan(a, p, [meter, attach]), throwsArgumentError);
    expect(() => plan(a, p, [meter, point]), throwsArgumentError);
  });

  test('record anchor without operations and later exact plan admission', () {
    final p = single('v');
    final empty = OutboxCandidateInventory.empty(partition());
    final anchored = empty.recordAnchor(p.anchor);
    expect(anchored.anchors, hasLength(1));
    expect(anchored.operations, isEmpty);
    expect(empty.anchors, isEmpty);
    expect(() => empty.admitPlan(p, withAnchor: false), throwsArgumentError);
    expect(() => anchored.admitPlan(p, withAnchor: true), throwsArgumentError);
    final admitted = anchored.admitPlan(p, withAnchor: false);
    expect(admitted.plans[p.identity.plan], same(p));
    expect(admitted.logicalBytes, p.anchor.logicalBytes + p.logicalBytes);
    expect(anchored.operations, isEmpty);
    expect(() => admitted.operations.clear(), throwsUnsupportedError);
  });

  test('atomic candidate admission same content and no partial state on limit', () {
    final p = single('v');
    final empty = OutboxCandidateInventory.empty(partition(),
      maxLogicalBytes: p.anchor.logicalBytes + p.logicalBytes - 1);
    expect(() => empty.admitPlan(p, withAnchor: true), throwsArgumentError);
    expect(empty.anchors, isEmpty);
    expect(empty.plans, isEmpty);
    expect(empty.logicalBytes, 0);
    final exact = OutboxCandidateInventory.empty(partition(),
      maxLogicalBytes: p.anchor.logicalBytes + p.logicalBytes);
    final admitted = exact.admitPlan(p, withAnchor: true);
    expect(admitted.anchors, hasLength(1));
    expect(admitted.operations, hasLength(1));
    expect(admitted.logicalBytes, exact.maxLogicalBytes);
    expect(() => admitted.admitPlan(p, withAnchor: false), throwsArgumentError);
  });

  test('ledger refuses plan identity reuse and operation reuse across distinct plans', () {
    final first = single('v');
    final admitted = OutboxCandidateInventory.empty(partition()).admitPlan(first, withAnchor: true);
    final reusedPlan = single('w', work: 'other', operation: 'other');
    final reusedOperation = single('w', work: 'other', planKey: 'other');
    final overlap = single('v', work: 'other', planKey: 'other', operation: 'other');
    for (final p in [reusedPlan, reusedOperation, overlap]) {
      expect(() => admitted.admitPlan(p, withAnchor: true), throwsArgumentError);
    }
    final distinct = single('w', work: 'other', planKey: 'other', operation: 'other');
    final next = admitted.admitPlan(distinct, withAnchor: true);
    expect(next.operations, hasLength(2));
    expect(next.plans, hasLength(2));
    expect(admitted.operations, hasLength(1));
  });

  test('later plan must match exact retained anchor and cannot cross epoch', () {
    final p = single('v');
    final a = OutboxCandidateInventory.empty(partition()).recordAnchor(p.anchor);
    final changed = anchor([vehicle('v', hm: 12.0)]);
    final id = planId();
    final altered = plan(changed, id, [op(changed, id, 'op-a', 0, hm(vehicle('v', hm: 12.0)))]);
    expect(() => a.admitPlan(altered, withAnchor: false), throwsArgumentError);
    expect(() => a.recordAnchor(changed), throwsArgumentError);
    expect(() => a.admitPlan(single('v', scope: partition(epoch: 'other')), withAnchor: true),
      throwsArgumentError);
    expect(a.admitPlan(p, withAnchor: false).operations, hasLength(1));
  });

  test('global plan and operation budgets preserve previous inventory', () {
    final p = single('v');
    final other = single('w', work: 'other', planKey: 'other', operation: 'other');
    for (final empty in [
      OutboxCandidateInventory.empty(partition(), maxPlans: 1),
      OutboxCandidateInventory.empty(partition(), maxOperations: 1),
    ]) {
      final first = empty.admitPlan(p, withAnchor: true);
      expect(() => first.admitPlan(other, withAnchor: true), throwsArgumentError);
      expect(first.anchors, hasLength(1));
      expect(first.plans, hasLength(1));
      expect(first.operations, hasLength(1));
    }
    expect(() => OutboxCandidateInventory.empty(partition(), maxPlans: 257), throwsArgumentError);
    expect(() => OutboxCandidateInventory.empty(partition(), maxOperations: 0), throwsArgumentError);
  });
}
