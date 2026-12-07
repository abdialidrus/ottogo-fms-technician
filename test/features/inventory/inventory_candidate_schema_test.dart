import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/features/inventory/data/inventory_fixture_codec.dart';
import 'package:ottogo_fms_technician/features/inventory/data/inventory_fixture_storage.dart';
import 'package:ottogo_fms_technician/features/inventory/domain/inventory_candidate_generation.dart';
import 'package:ottogo_fms_technician/features/inventory/data/inventory_candidate_database.dart';
import 'package:sqlite3/sqlite3.dart';

String get store => InventoryCandidateDatabase.fixtureBinding.storeId.value;
List<String> scope({String? storeId, String org = 'org-a',
  String group = 'group-a', String epoch = 'epoch-a'}) =>
    [storeId ?? store, org, group, epoch];
List<String> generation(List<String> partition, {String kind = 'vehicle',
  String id = 'g1'}) => [...partition, kind, id];

const keyColumns = 'store_id, organization_id, group_id, entitlement_epoch, '
    'inventory_kind, generation_id';
Future<void> insert(InventoryFixtureInsert input, InventoryCandidateDatabase db) =>
    db.customStatement(
      'INSERT INTO ${input.table} (${input.columns}) VALUES '
      '(${List.filled(input.values.length, '?').join(', ')})',
      input.values,
    );

/// Fixed test-only SQL identifiers, never a production input boundary.
final class InventoryFixtureInsert {
  const InventoryFixtureInsert(this.table, this.columns, this.values);
  final String table, columns;
  final List<Object?> values;
}

Future<void> partition(InventoryCandidateDatabase db, List<String> key) =>
    insert(InventoryFixtureInsert('inventory_workspace_partitions',
      'store_id, organization_id, group_id, entitlement_epoch', key), db);
Future<void> root(InventoryCandidateDatabase db, List<String> key) =>
    insert(InventoryFixtureInsert('inventory_generations', keyColumns, key), db);
Future<void> pointer(InventoryCandidateDatabase db, List<String> key) =>
    insert(InventoryFixtureInsert('active_inventory_generations', keyColumns, key), db);
Future<void> vehicleManifest(InventoryCandidateDatabase db, List<String> key, {
  int total = 0, int? count, int pages = 1, int effective = 20,
  String coverage = 'completeObserved',
}) => insert(InventoryFixtureInsert('inventory_vehicle_manifests',
    '$keyColumns, coverage, expected_total, record_count, page_count, '
    'requested_page_size, effective_page_size, observed_from_us, observed_through_us',
    [...key, coverage, total, count ?? total, pages, 20, effective, 1000001, 1000002]), db);
Future<void> gpsManifest(InventoryCandidateDatabase db, List<String> key, {
  int count = 0, int pages = 1, int members = 0, int terminal = 1,
  String coverage = 'unverified', int unassignedFrom = 1000003,
}) => insert(InventoryFixtureInsert('inventory_gps_manifests',
    '$keyColumns, coverage, record_count, page_count, requested_page_size, '
    'terminal_empty, unassigned_count, list_from_us, list_through_us, '
    'unassigned_from_us, unassigned_through_us',
    [...key, coverage, count, pages, 10, terminal, members,
      1000001, 1000002, unassignedFrom, 1000004]), db);
Future<void> vehicle(InventoryCandidateDatabase db, List<String> key, {
  String id = 'v1', Object active = 0, String? plate = 'B 1234 XYZ',
  String? name = '', String? typeId, String? typeLabel,
}) => insert(InventoryFixtureInsert('inventory_vehicle_records',
    '$keyColumns, record_id, active, plate_number, name, type_id, type_label, '
    'hour_meter, current_odometer_km, hour_meter_updated_at_us',
    [...key, id, active, plate, name, typeId, typeLabel, -1.25, 0.0, 1767225600123456]), db);
Future<void> group(InventoryCandidateDatabase db, List<String> key, {
  String id = 'v1', String member = 'group-a', int position = 0,
}) => insert(InventoryFixtureInsert('inventory_vehicle_groups',
    '$keyColumns, record_id, member_group_id, position', [...key, id, member, position]), db);
Future<void> gps(InventoryCandidateDatabase db, List<String> key, {
  String id = 'd1', int active = 0, int matchingActive = 1,
  String external = '000Ab',
}) => insert(InventoryFixtureInsert('inventory_gps_records',
    '$keyColumns, record_id, active, matching_group_active, external_id, sim_number',
    [...key, id, active, matchingActive, external, '001234']), db);
Future<void> evidence(InventoryCandidateDatabase db, List<String> key, {
  String id = 'd1', int active = 0,
}) => insert(InventoryFixtureInsert('inventory_unassigned_evidence',
    '$keyColumns, record_id, active', [...key, id, active]), db);

InventoryCandidatePartition fixturePartition() {
  final binding = InventoryCandidateDatabase.fixtureBinding;
  return InventoryCandidatePartition(binding: binding,
    workspace: WorkspaceIdentity(owner: binding.owner, organizationId: 'org-a',
      groupId: 'group-a', epoch: 'epoch-a'));
}

Matcher get rejected => throwsA(isA<SqliteException>());

void main() {
  late InventoryCandidateDatabase db;
  setUp(() => db = InventoryCandidateDatabase.syntheticMemory());
  tearDown(() => db.close());

  test('fixed synthetic identity and foreign key enforcement', () async {
    final row = await db.customSelect('SELECT * FROM inventory_fixture_identity').getSingle();
    expect(row.read<String>('store_id'), store);
    expect(row.read<String>('account_id'), 'synthetic-inventory-a');
    expect(row.read<String>('environment'), 'development');
    expect(row.read<String>('api_base'), 'https://inventory-fixture.example.invalid/api/');
    expect(row.read<int>('schema_version'), 1);
    expect((await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), 1);
    expect((await db.customSelect('PRAGMA foreign_keys').getSingle()).read<int>('foreign_keys'), 1);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    await expectLater(partition(db, scope(storeId: 'd' * 32)), rejected);
    await expectLater(db.customStatement(
      "UPDATE inventory_fixture_identity SET account_id = 'synthetic-inventory-b'",
    ), rejected);
  });

  test('generation requires exact partition, valid kind and opaque ID', () async {
    await partition(db, scope());
    for (final other in [scope(org: 'org-b'), scope(group: 'group-b'), scope(epoch: 'epoch-b')]) {
      await expectLater(root(db, generation(other)), rejected);
    }
    for (final bad in ['*', '..', 'g/1', 'g\u0000x']) {
      await expectLater(root(db, generation(scope(), id: bad)), rejected);
    }
    await expectLater(root(db, generation(scope(), kind: 'other')), rejected);
    await root(db, generation(scope()));
    await root(db, generation(scope(), kind: 'gps'));
    await expectLater(root(db, generation(scope())), rejected);
  });

  test('vehicle manifest enforces exact kind and attainable pagination', () async {
    final key = generation(scope());
    await partition(db, scope());
    await root(db, key);
    await root(db, generation(scope(), kind: 'gps'));
    await expectLater(vehicleManifest(db, generation(scope(), kind: 'gps')), rejected);
    await expectLater(vehicleManifest(db, key, total: 4001, pages: 200), rejected);
    await expectLater(vehicleManifest(db, key, total: 201, effective: 1, pages: 200), rejected);
    await expectLater(vehicleManifest(db, key, total: 1, count: 0), rejected);
    await expectLater(vehicleManifest(db, key, total: 21), rejected);
    await expectLater(vehicleManifest(db, key, effective: 21), rejected);
    await expectLater(vehicleManifest(db, key, coverage: 'unverified'), rejected);
    await vehicleManifest(db, key, total: 4000, pages: 200);
  });

  test('GPS coverage unverified and terminal empty consumes page budget', () async {
    final key = generation(scope(), kind: 'gps');
    await partition(db, scope());
    await root(db, key);
    await expectLater(gpsManifest(db, key, coverage: 'completeObserved'), rejected);
    await expectLater(gpsManifest(db, key, terminal: 0), rejected);
    await expectLater(gpsManifest(db, key, count: 1991, pages: 200), rejected);
    await expectLater(gpsManifest(db, key, count: 1, pages: 3), rejected);
    await expectLater(gpsManifest(db, key, members: 1), rejected);
    await expectLater(gpsManifest(db, key, unassignedFrom: 1000001), rejected);
    await gpsManifest(db, key, count: 1990, pages: 200, members: 1990);
  });

  test('vehicle payload requires correct manifest and preserves collisions', () async {
    final key = generation(scope());
    await partition(db, scope());
    await root(db, key);
    await expectLater(vehicle(db, key), rejected);
    await vehicleManifest(db, key, total: 2);
    await vehicle(db, key, id: 'A');
    await vehicle(db, key, id: 'a');
    await expectLater(vehicle(db, key, id: 'A'), rejected);
    expect(await db.customSelect('SELECT * FROM inventory_vehicle_records').get(), hasLength(2));
  });

  test('vehicle nullable references and meter values retain typed storage', () async {
    final key = generation(scope());
    await partition(db, scope());
    await root(db, key);
    await vehicleManifest(db, key, total: 1);
    await expectLater(vehicle(db, key, active: 2), rejected);
    await expectLater(vehicle(db, key, name: 'é' * 513), rejected);
    await expectLater(vehicle(db, key, typeLabel: 'orphan label'), rejected);
    await vehicle(db, key, typeId: 'type-a');
    final row = await db.customSelect('SELECT * FROM inventory_vehicle_records').getSingle();
    expect(row.read<int>('active'), 0);
    expect(row.read<String>('name'), '');
    expect(row.data['type_label'], isNull);
    expect(row.read<double>('hour_meter'), -1.25);
    expect(row.read<double>('current_odometer_km'), 0.0);
    expect(row.data['odometer_base_km'], isNull);
    expect(row.read<int>('hour_meter_updated_at_us'), 1767225600123456);
  });

  test('group rows require exact vehicle and unique bounded position', () async {
    final key = generation(scope());
    await partition(db, scope());
    await root(db, key);
    await vehicleManifest(db, key, total: 1);
    await expectLater(group(db, key), rejected);
    await vehicle(db, key);
    await group(db, key);
    await expectLater(group(db, key, position: 1), rejected);
    await expectLater(group(db, key, member: 'other'), rejected);
    await expectLater(group(db, key, member: 'other', position: 128), rejected);
    await group(db, key, member: 'other', position: 1);
    await expectLater(db.customStatement('DELETE FROM inventory_vehicle_records'), rejected);
    expect(await db.customSelect('SELECT * FROM inventory_vehicle_groups').get(), hasLength(2));
  });

  test('GPS rows require GPS manifest and active matching group flag', () async {
    final key = generation(scope(), kind: 'gps');
    await partition(db, scope());
    await root(db, key);
    await expectLater(gps(db, key), rejected);
    await gpsManifest(db, key, count: 2, pages: 2);
    await expectLater(gps(db, key, matchingActive: 0), rejected);
    await gps(db, key, id: 'A');
    await gps(db, key, id: 'a');
    final rows = await db.customSelect('SELECT * FROM inventory_gps_records').get();
    expect(rows.map((r) => r.read<String>('external_id')), everyElement('000Ab'));
    expect(rows.map((r) => r.read<String>('sim_number')), everyElement('001234'));
    expect(rows.map((r) => r.data['is_plug_and_play']), everyElement(isNull));
  });

  test('unassigned membership requires same generation device and active flag', () async {
    final key = generation(scope(), kind: 'gps');
    await partition(db, scope());
    await root(db, key);
    await gpsManifest(db, key, count: 1, pages: 2, members: 1);
    await expectLater(evidence(db, key), rejected);
    await gps(db, key);
    await expectLater(evidence(db, key, active: 1), rejected);
    await expectLater(evidence(db, generation(scope(), kind: 'gps', id: 'g2')), rejected);
    await expectLater(evidence(db, generation(scope(epoch: 'epoch-b'), kind: 'gps')), rejected);
    await evidence(db, key);
    await expectLater(evidence(db, key), rejected);
    await expectLater(db.customStatement('DELETE FROM inventory_gps_records'), rejected);
  });

  test('independent kind pointers and epoch isolation with restricted deletion', () async {
    final v = generation(scope());
    final g = generation(scope(), kind: 'gps');
    await partition(db, scope());
    await root(db, v);
    await expectLater(pointer(db, g), rejected);
    await root(db, g);
    await expectLater(pointer(db, generation(scope(epoch: 'epoch-b'))), rejected);
    // Intentional raw schema test: FK does not prove complete generation.
    await pointer(db, v);
    await pointer(db, g);
    await root(db, generation(scope(), id: 'g2'));
    await expectLater(pointer(db, generation(scope(), id: 'g2')), rejected);
    await expectLater(db.customStatement('DELETE FROM inventory_generations'), rejected);
    expect(await db.customSelect('SELECT * FROM active_inventory_generations').get(), hasLength(2));
  });

  test('transaction failure retains both prior independent pointers', () async {
    final v = generation(scope());
    final g = generation(scope(), kind: 'gps');
    final next = generation(scope(), id: 'g2');
    await partition(db, scope());
    await root(db, v);
    await root(db, g);
    await pointer(db, v);
    await pointer(db, g);
    await expectLater(db.transaction(() async {
      await root(db, next);
      await vehicleManifest(db, next, total: 1);
      await vehicle(db, next);
      await group(db, next);
      await db.customStatement(
        "UPDATE active_inventory_generations SET generation_id = 'g2' WHERE inventory_kind = 'vehicle'",
      );
      await vehicle(db, next);
    }), rejected);
    final pointers = await db.customSelect('SELECT * FROM active_inventory_generations').get();
    expect(pointers.map((r) => r.read<String>('generation_id')), everyElement('g1'));
    expect(await db.customSelect('SELECT * FROM inventory_generations').get(), hasLength(2));
    expect(await db.customSelect('SELECT * FROM inventory_vehicle_records').get(), isEmpty);
    expect(await db.customSelect('SELECT * FROM inventory_vehicle_groups').get(), isEmpty);
  });

  test('kind-specific absence allows shared workspace but rejects orphaned kind root', () async {
    final selected = fixturePartition();
    await partition(db, scope());
    await root(db, generation(scope()));
    await db.transaction(() async {
      await InventoryFixtureStorage.requireBinding(db, selected, () {});
      await InventoryFixtureStorage.requireAbsent(db, selected, InventoryGenerationKind.gps, () {});
      await expectLater(InventoryFixtureStorage.requireAbsent(
        db, selected, InventoryGenerationKind.vehicle, () {}), throwsFormatException);
    });
  });

  test('reconstruction refuses missing and noncontiguous vehicle group membership', () async {
    final key = generation(scope());
    final id = InventoryGenerationIdentity(partition: fixturePartition(),
      kind: InventoryGenerationKind.vehicle, generationId: 'g1');
    await partition(db, scope());
    await root(db, key);
    await vehicleManifest(db, key, total: 1);
    await vehicle(db, key, name: 'A');
    await expectLater(db.transaction(() => InventoryFixtureStorage.reconstruct(db, id, () {})),
        throwsFormatException);
    await group(db, key, position: 1);
    await expectLater(db.transaction(() => InventoryFixtureStorage.reconstruct(db, id, () {})),
        throwsFormatException);
    await db.customStatement('UPDATE inventory_vehicle_groups SET position = 0');
    final original = await db.transaction(() => InventoryFixtureStorage.reconstruct(db, id, () {}));
    expect(original, isA<InventoryVehicleGeneration>());
    await db.customStatement("UPDATE inventory_vehicle_records SET name = 'B'");
    final changed = await db.transaction(() => InventoryFixtureStorage.reconstruct(db, id, () {}));
    expect(changed.logicalBytes, original.logicalBytes);
    expect(() => InventoryFixtureCodec.requireEquivalent(original, changed), throwsFormatException);
  });

  test('GPS reconstruction rejects missing manifest or mismatched evidence count', () async {
    final key = generation(scope(), kind: 'gps');
    final id = InventoryGenerationIdentity(partition: fixturePartition(),
      kind: InventoryGenerationKind.gps, generationId: 'g1');
    await partition(db, scope());
    await root(db, key);
    await expectLater(db.transaction(() => InventoryFixtureStorage.reconstruct(db, id, () {})),
        throwsStateError);
    await gpsManifest(db, key, count: 1, pages: 2, members: 1);
    await gps(db, key);
    await expectLater(db.transaction(() => InventoryFixtureStorage.reconstruct(db, id, () {})),
        throwsFormatException);
    await evidence(db, key);
    final result = await db.transaction(() => InventoryFixtureStorage.reconstruct(db, id, () {}))
        as InventoryGpsGeneration;
    expect(result.manifest.completenessVerified, isFalse);
    expect(result.rows.single.simNumber, '001234');
    expect(result.unassigned.single.deviceId, 'd1');
  });
}
