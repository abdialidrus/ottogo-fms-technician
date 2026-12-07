import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/session/domain/profile_entitlement_facts.dart';
import 'package:ottogo_fms_technician/core/session/domain/session_ports.dart';
import 'package:ottogo_fms_technician/core/session/domain/synthetic_entitlement_policy.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_candidate_generation.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_candidate_limits.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_candidate_ports.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_candidate_rows.dart';

final anchor = DateTime.utc(2026, 1, 1);
InventoryObservationInterval interval() =>
    InventoryObservationInterval(from: anchor, through: anchor);

InventoryCandidatePartition scope({
  String org = 'org-a', String group = 'group-a', String epoch = 'epoch-a',
  AccountStoreBinding? binding, AccountStoreIdentity? workspaceOwner,
}) {
  final selected = binding ?? InventoryCandidatePartition.fixtureBinding;
  return InventoryCandidatePartition(
    binding: selected,
    workspace: WorkspaceIdentity(owner: workspaceOwner ?? selected.owner,
        organizationId: org, groupId: group, epoch: epoch),
  );
}

InventoryGenerationIdentity identity({
  InventoryCandidatePartition? partition,
  InventoryGenerationKind kind = InventoryGenerationKind.vehicle,
  String id = 'g1',
}) => InventoryGenerationIdentity(
  partition: partition ?? scope(), kind: kind, generationId: id,
);

InventoryVehicleManifest vehicleManifest({
  InventoryGenerationIdentity? id, int total = 0, int? count,
  int limit = 20, int? pages,
}) => InventoryVehicleManifest(
  identity: id ?? identity(), interval: interval(),
  expectedTotal: total, recordCount: count ?? total, effectivePageSize: limit,
  pageCount: pages ?? (total == 0 || limit < 1 ? 1 : (total + limit - 1) ~/ limit),
);

InventoryGpsManifest gpsManifest({
  InventoryGenerationIdentity? id, int count = 0, int pages = 1,
  int membership = 0, bool terminal = true,
  InventoryObservationInterval? unassignedInterval,
}) => InventoryGpsManifest(
  identity: id ?? identity(kind: InventoryGenerationKind.gps),
  listInterval: interval(), unassignedInterval: unassignedInterval ?? interval(),
  recordCount: count, pageCount: pages, unassignedCount: membership,
  observedTerminalEmpty: terminal,
);

InventoryVehicleRow vehicle(String id, {
  String org = 'org-a', Iterable<String> groups = const ['group-a'],
  String? plate = 'B 1234 XYZ', String? name, InventoryMeterReference? meter,
}) => InventoryVehicleRow(
  id: id, organizationId: org, groupIds: groups, active: false,
  meter: meter ?? InventoryMeterReference(vehicleId: id),
  plateNumber: plate, name: name,
);

InventoryGpsRow gps(String id, {
  String org = 'org-a', String group = 'group-a', bool groupActive = true,
  bool active = false, String? externalId = '000Ab', String? sim = '001234',
}) => InventoryGpsRow(
  id: id, active: active,
  group: InventoryGpsGroup(id: group, organizationId: org, active: groupActive),
  externalId: externalId, simNumber: sim,
);

void main() {
  test('identity binds kind generation and every partition dimension', () {
    final id = identity();
    expect(id, identity());
    expect(id.hashCode, identity().hashCode);
    final otherOwner = AccountStoreIdentity(
      environment: StorageEnvironment.development,
      apiBase: Uri.parse('https://inventory-fixture.example.invalid/api/'),
      accountId: 'synthetic-inventory-b',
    );
    for (final other in [
      identity(kind: InventoryGenerationKind.gps), identity(id: 'g2'),
      identity(partition: scope(org: 'org-b')),
      identity(partition: scope(group: 'group-b')),
      identity(partition: scope(epoch: 'epoch-b')),
      identity(partition: scope(binding: AccountStoreBinding(
        owner: otherOwner, storeId: StoreId('d' * 32),
      ))),
    ]) {
      expect(id, isNot(other));
    }
    expect(id.toString(), 'InventoryGenerationIdentity(redacted)');
  });

  test('foreign fixture owner store pairing and workspace owner rejected', () {
    final binding = InventoryCandidatePartition.fixtureBinding;
    for (final owner in [
      AccountStoreIdentity(environment: StorageEnvironment.development,
        apiBase: Uri.parse('https://master-fixture.example.invalid/api/'),
        accountId: 'synthetic-master-a'),
      AccountStoreIdentity(environment: StorageEnvironment.production,
        apiBase: binding.owner.apiBase, accountId: binding.owner.accountId),
      AccountStoreIdentity(environment: StorageEnvironment.development,
        apiBase: binding.owner.apiBase, accountId: 'real-account'),
    ]) {
      expect(() => scope(binding: AccountStoreBinding(owner: owner,
          storeId: binding.storeId)), throwsArgumentError);
      expect(() => scope(workspaceOwner: owner), throwsArgumentError);
    }
    expect(() => scope(binding: AccountStoreBinding(owner: binding.owner,
        storeId: StoreId('d' * 32))), throwsArgumentError);
  });

  test('exact identifiers and lossless bounded nullable text', () {
    for (final value in ['', '*', '..', 'a/b', 'a\n', 'a' * 129]) {
      expect(() => identity(id: value), throwsArgumentError);
      expect(() => vehicle(value), throwsArgumentError);
    }
    for (final value in ['a\u0000', '\u0085', 'é' * 513, String.fromCharCode(0xd800)]) {
      expect(() => vehicle('v', name: value), throwsArgumentError);
    }
    expect(vehicle('A').id, 'A');
    expect(vehicle('a', name: '').name, '');
    expect(vehicle('a', name: 'é' * 512).name, 'é' * 512);
    expect(vehicle('a', name: String.fromCharCodes([0xd83d, 0xde80])).name,
        String.fromCharCodes([0xd83d, 0xde80]));
  });

  test('vehicle group evidence bounded unique immutable and nonempty', () {
    for (final groups in <List<String>>[
      [], ['group-a', 'group-a'],
      List.generate(129, (i) => 'group-$i'),
    ]) {
      expect(() => vehicle('v', groups: groups), throwsArgumentError);
    }
    final groups = ['group-a'];
    final row = vehicle('v', groups: groups);
    groups.clear();
    expect(row.groupIds, ['group-a']);
    expect(() => row.groupIds.clear(), throwsUnsupportedError);
  });

  test('meter reference preserves null zero finite negative and UTC precision', () {
    final at = anchor.add(const Duration(microseconds: 123));
    final meter = InventoryMeterReference(vehicleId: 'v',
      hourMeter: -1.25, currentOdometerKm: 0, hourMeterUpdatedAt: at);
    final row = vehicle('v', meter: meter);
    expect(row.active, isFalse);
    expect(row.meter.hourMeter, -1.25);
    expect(row.meter.currentOdometerKm, 0);
    expect(row.meter.odometerBaseKm, isNull);
    expect(row.meter.hourMeterUpdatedAt, at);
    expect(() => vehicle('other', meter: meter), throwsArgumentError);
    for (final number in [double.nan, double.infinity, double.negativeInfinity]) {
      expect(() => InventoryMeterReference(vehicleId: 'v', hourMeter: number),
          throwsArgumentError);
    }
    expect(() => InventoryMeterReference(vehicleId: 'v', updatedAt: anchor.toLocal()),
        throwsArgumentError);
  });

  test('vehicle manifest requires nested attainable page counts', () {
    expect(vehicleManifest(total: 4000).pageCount, 200);
    expect(vehicleManifest(total: 51, limit: 10).pageCount, 6);
    expect(vehicleManifest().coverage, InventoryCoverage.completeObserved);
    for (final build in <InventoryVehicleManifest Function()>[
      () => vehicleManifest(total: 4001),
      () => vehicleManifest(total: 201, limit: 1),
      () => vehicleManifest(total: 1, count: 0),
      () => vehicleManifest(total: 21, pages: 1),
      () => vehicleManifest(limit: 0),
      () => vehicleManifest(limit: 21),
      () => vehicleManifest(id: identity(kind: InventoryGenerationKind.gps)),
    ]) {
      expect(build, throwsArgumentError);
    }
  });

  test('vehicle generation denies wrong scope duplicate and count mismatch', () {
    final manifest = vehicleManifest(total: 2);
    for (final rows in <List<InventoryVehicleRow>>[
      [vehicle('a')], [vehicle('a'), vehicle('a')],
      [vehicle('a'), vehicle('b', org: 'org-b')],
      [vehicle('a'), vehicle('b', groups: ['group-b'])],
      [vehicle('a'), vehicle('b'), vehicle('c')],
    ]) {
      expect(() => InventoryVehicleGeneration(manifest: manifest, rows: rows),
          throwsArgumentError);
    }
  });

  test('alternate plate collisions preserved without unique constraint', () {
    final rows = [vehicle('A'), vehicle('a')];
    final generation = InventoryVehicleGeneration(
      manifest: vehicleManifest(total: 2), rows: rows,
    );
    rows.clear();
    expect(generation.rows.map((r) => r.id), ['A', 'a']);
    expect(generation.rows.map((r) => r.plateNumber), everyElement('B 1234 XYZ'));
    expect(() => generation.rows.clear(), throwsUnsupportedError);
  });

  test('GPS manifest includes empty terminal page and never claims completeness', () {
    final manifest = gpsManifest(count: 1990, pages: 200);
    expect(manifest.requestedPageSize, 10);
    expect(manifest.observedTerminalEmpty, isTrue);
    expect(manifest.completenessVerified, isFalse);
    expect(manifest.coverage, InventoryCoverage.unverified);
    expect(gpsManifest(count: 3, pages: 4).recordCount, 3);
    for (final build in <InventoryGpsManifest Function()>[
      () => gpsManifest(count: 1991, pages: 200),
      () => gpsManifest(count: 2000, pages: 201),
      () => gpsManifest(count: 1, pages: 1),
      () => gpsManifest(count: 1, pages: 3),
      () => gpsManifest(count: 0, pages: 2),
      () => gpsManifest(terminal: false),
      () => gpsManifest(membership: 1),
      () => gpsManifest(id: identity()),
    ]) {
      expect(build, throwsArgumentError);
    }
  });

  test('observation timestamps must be UTC and sequential', () {
    expect(() => InventoryObservationInterval(from: anchor.toLocal(), through: anchor),
        throwsArgumentError);
    expect(() => InventoryObservationInterval(
      from: anchor, through: anchor.subtract(const Duration(seconds: 1))),
      throwsArgumentError);
    expect(() => gpsManifest(unassignedInterval: InventoryObservationInterval(
      from: anchor.subtract(const Duration(seconds: 1)), through: anchor)),
      throwsArgumentError);
  });

  test('GPS row requires active matching group but preserves inactive device', () {
    expect(() => gps('a', groupActive: false), throwsArgumentError);
    final manifest = gpsManifest(count: 1, pages: 2);
    for (final row in [gps('a', org: 'org-b'), gps('a', group: 'group-b')]) {
      expect(() => InventoryGpsGeneration(manifest: manifest, rows: [row], unassigned: []),
          throwsArgumentError);
    }
    final row = gps('a');
    final generation = InventoryGpsGeneration(manifest: manifest, rows: [row], unassigned: []);
    expect(generation.rows.single.active, isFalse);
    expect(row.externalId, '000Ab');
    expect(row.simNumber, '001234');
    expect(row.isPlugAndPlay, isNull);
  });

  test('GPS allows duplicate alternate identifier but not duplicate primary ID', () {
    final manifest = gpsManifest(count: 2, pages: 2);
    final valid = InventoryGpsGeneration(manifest: manifest,
        rows: [gps('A'), gps('a')], unassigned: []);
    expect(valid.rows.map((r) => r.externalId), everyElement('000Ab'));
    expect(() => InventoryGpsGeneration(manifest: manifest,
        rows: [gps('a'), gps('a')], unassigned: []), throwsArgumentError);
    expect(() => InventoryGpsGeneration(manifest: manifest,
        rows: [gps('a')], unassigned: []), throwsArgumentError);
  });

  test('unassigned summary compares overlapping fields before minimization', () {
    final device = gps('a');
    final evidence = InventoryUnassignedEvidence.fromSummary(device: device,
      deviceId: 'a', active: false, externalId: '000Ab', simNumber: '001234');
    expect(evidence.deviceId, 'a');
    expect(evidence.active, isFalse);
    expect(() => InventoryUnassignedEvidence.fromSummary(device: device,
      deviceId: 'a', active: false, externalId: '000AB'), throwsArgumentError);
    expect(() => InventoryUnassignedEvidence.fromSummary(device: device,
      deviceId: 'a', active: false, simNumber: '1234'), throwsArgumentError);
    expect(() => InventoryUnassignedEvidence.fromSummary(device: device,
      deviceId: 'b', active: false), throwsArgumentError);
    expect(() => InventoryUnassignedEvidence.fromSummary(device: device,
      deviceId: 'a', active: true), throwsArgumentError);
    expect(InventoryUnassignedEvidence.fromSummary(device: device,
      deviceId: 'a', active: false).deviceId, 'a');
  });

  test('GPS intersection validates membership duplicates and count, copies collections', () {
    final manifest = gpsManifest(count: 2, pages: 2, membership: 2);
    final a = InventoryUnassignedEvidence(deviceId: 'a', active: false);
    final b = InventoryUnassignedEvidence(deviceId: 'b', active: false);
    final rows = [gps('a'), gps('b')];
    for (final membership in <List<InventoryUnassignedEvidence>>[
      [a], [a, a], [a, InventoryUnassignedEvidence(deviceId: 'other', active: false)],
      [a, InventoryUnassignedEvidence(deviceId: 'b', active: true)],
    ]) {
      expect(() => InventoryGpsGeneration(manifest: manifest,
          rows: rows, unassigned: membership), throwsArgumentError);
    }
    final membership = [a, b];
    final candidate = InventoryGpsGeneration(manifest: manifest,
        rows: rows, unassigned: membership);
    rows.clear();
    membership.clear();
    expect(candidate.rows, hasLength(2));
    expect(candidate.unassigned, hasLength(2));
    expect(() => candidate.unassigned.clear(), throwsUnsupportedError);
  });

  test('observed empty generations retain distinct coverage', () {
    final v = InventoryVehicleGeneration(manifest: vehicleManifest(), rows: []);
    final g = InventoryGpsGeneration(manifest: gpsManifest(), rows: [], unassigned: []);
    expect(v.coverage, InventoryCoverage.completeObserved);
    expect(g.coverage, InventoryCoverage.unverified);
    expect(v.logicalBytes, 0);
    expect(g.logicalBytes, 0);
    expect(g.observedFrom, anchor);
    expect(g.observedThrough, anchor);
  });

  test('generation logical budget is enforced during accumulation', () {
    final label = 'x' * InventoryCandidateLimits.maxTextBytes;
    final rows = List.generate(2000, (i) => InventoryVehicleRow(
      id: 'v-$i', organizationId: 'org-a', groupIds: ['group-a'],
      active: true, meter: InventoryMeterReference(vehicleId: 'v-$i'),
      name: label, plateNumber: label, vin: label, gpsPlacement: label, fuelSource: label,
    ));
    expect(() => InventoryVehicleGeneration(
      manifest: vehicleManifest(total: rows.length), rows: rows), throwsArgumentError);
  });

  test('publication precondition cannot cross kind or scope or reuse same identity', () {
    final next = identity(id: 'g2');
    expect(InventoryPublicationRequest(next: next, expectedPrevious: null).next, next);
    expect(InventoryPublicationRequest(next: next, expectedPrevious: identity()).expectedPrevious,
        identity());
    for (final prior in [next, identity(kind: InventoryGenerationKind.gps),
        identity(partition: scope(epoch: 'epoch-b'))]) {
      expect(() => InventoryPublicationRequest(next: next, expectedPrevious: prior),
          throwsArgumentError);
    }
  });

  test('inventory fixture profile cannot establish session operation or offline admission', () {
    final workspace = scope().workspace;
    final facts = ProfileEntitlementFacts(
      owner: workspace.owner, accountActive: true, firstLogin: false,
      organizationId: workspace.organizationId, nestedOrganizationId: workspace.organizationId,
      organizationActive: true, userType: 'SYNTHETIC_TECHNICIAN', orgRole: 'fixture',
      modules: const [
        ProfileModuleFact(key: 'fixture.vehicle.read', active: true, granted: true,
            packageKey: 'fixture.inventory', action: 'read'),
        ProfileModuleFact(key: 'fixture.gps.read', active: true, granted: true,
            packageKey: 'fixture.inventory', action: 'read'),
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
