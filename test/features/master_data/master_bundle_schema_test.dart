import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/features/master_data/data/master_bundle_database.dart';
import 'package:ottogo_fms_technician/features/master_data/data/master_fixture_integrity.dart';
import 'package:ottogo_fms_technician/features/master_data/data/master_fixture_bundle_reader.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_bundle_rows.dart';
import 'package:ottogo_fms_technician/features/master_data/domain/master_bundle.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:sqlite3/sqlite3.dart';

final binding = MasterBundleDatabase.fixtureBinding;
String get store => binding.storeId.value;

List<Object> scope({
  String? storeId, String org = 'org-a', String group = 'group-a',
  String epoch = 'epoch-a',
}) => [storeId ?? store, org, group, epoch];

List<Object> generation(List<Object> workspace, [String id = 'g1']) =>
    [...workspace, id];

Future<void> partition(MasterBundleDatabase db, List<Object> key) =>
    db.customStatement('INSERT INTO master_workspace_partitions VALUES (?, ?, ?, ?)', key);

Future<void> bundle(MasterBundleDatabase db, List<Object> key) =>
    db.customStatement('INSERT INTO master_bundle_generations VALUES (?, ?, ?, ?, ?)', key);

Future<void> manifest(
  MasterBundleDatabase db, List<Object> key, String kind, {
  int total = 0, int? count, int pages = 1, int? requested, int? effective,
  String? evidence, String coverage = 'completeObserved',
  int from = 1000001, int through = 1000002,
}) {
  final root = kind == 'dataSources';
  final size = requested ?? (root ? 10 : 50);
  return db.customStatement(
    'INSERT INTO master_dataset_manifests VALUES '
    '(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [...key, kind, coverage, total, count ?? total, pages, size,
      effective ?? size, evidence ?? (root ? 'rootTotalRequestContext' : 'nestedServer'),
      from, through],
  );
}

Future<void> orgRecord(
  MasterBundleDatabase db, List<Object> key, {
  String kind = 'organizations', String id = 'org-record',
  Object active = 1, String name = 'Fixture',
}) => db.customStatement(
  'INSERT INTO master_organization_records VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
  [...key, kind, id, name, 'ORG', active],
);

Future<void> activate(MasterBundleDatabase db, List<Object> key) =>
    db.customStatement('INSERT INTO active_master_bundles VALUES (?, ?, ?, ?, ?)', key);

MasterBundlePartition fixturePartition({String epoch = 'epoch-a'}) =>
    MasterBundlePartition(binding: binding, workspace: WorkspaceIdentity(
      owner: binding.owner, organizationId: 'org-a', groupId: 'group-a', epoch: epoch,
    ));

Matcher get constraintFailure => throwsA(isA<SqliteException>());

void main() {
  late MasterBundleDatabase db;
  setUp(() => db = MasterBundleDatabase.syntheticMemory());
  tearDown(() => db.close());

  test('generated fixture seeds one fixed owner and enables foreign keys', () async {
    final row = await db.customSelect('SELECT * FROM master_fixture_identity').getSingle();
    expect(row.read<String>('store_id'), store);
    expect(row.read<String>('account_id'), binding.owner.accountId);
    expect(row.read<String>('environment'), binding.owner.environment.name);
    expect(row.read<String>('api_base'), binding.owner.apiBase.toString());
    expect(row.read<int>('schema_version'), 1);
    expect((await db.customSelect('PRAGMA foreign_keys').getSingle())
        .read<int>('foreign_keys'), 1);
    expect((await db.customSelect('PRAGMA user_version').getSingle())
        .read<int>('user_version'), 1);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  });

  test('fixed owner rejects second identity and different store', () async {
    await expectLater(db.customStatement(
      'INSERT INTO master_fixture_identity VALUES (2, ?, ?, ?, ?, 1)',
      ['b' * 32, 'development', binding.owner.apiBase.toString(), 'synthetic-master-b'],
    ), constraintFailure);
    await expectLater(db.customStatement(
      'UPDATE master_fixture_identity SET account_id = ?',
      ['synthetic-master-b'],
    ), constraintFailure);
    await expectLater(partition(db, scope(storeId: 'b' * 32)), constraintFailure);
    expect(await db.customSelect('SELECT * FROM master_fixture_identity').get(), hasLength(1));
  });

  test('bundle requires exact organization group and epoch parent', () async {
    final selected = scope();
    await partition(db, selected);
    for (final other in [scope(org: 'org-b'), scope(group: 'group-b'), scope(epoch: 'epoch-b')]) {
      await expectLater(bundle(db, generation(other)), constraintFailure);
    }
    await bundle(db, generation(selected));
    await expectLater(bundle(db, generation(selected)), constraintFailure);
    expect(await db.customSelect('SELECT * FROM master_bundle_generations').get(), hasLength(1));
  });

  test('opaque identifiers reject wildcard and path labels', () async {
    for (final invalid in ['', '*', '..', 'a/b', 'a b']) {
      await expectLater(partition(db, scope(group: invalid)), constraintFailure);
    }
    await partition(db, scope());
    await expectLater(bundle(db, generation(scope(), 'g/1')), constraintFailure);
  });

  test('manifest rejects unsupported kind coverage and pagination arithmetic', () async {
    final key = generation(scope());
    await partition(db, scope());
    await bundle(db, key);
    await expectLater(manifest(db, key, 'other'), constraintFailure);
    await expectLater(manifest(db, key, 'organizations', coverage: 'partial'), constraintFailure);
    await expectLater(manifest(db, key, 'organizations', total: 1, count: 0), constraintFailure);
    await expectLater(manifest(db, key, 'organizations', total: 51), constraintFailure);
    await expectLater(manifest(db, key, 'organizations', effective: 51), constraintFailure);
    await expectLater(manifest(db, key, 'dataSources', total: 2001, pages: 201), constraintFailure);
    await expectLater(manifest(db, key, 'dataSources', effective: 5), constraintFailure);
    await expectLater(manifest(db, key, 'dataSources', evidence: 'nestedServer'), constraintFailure);
    await expectLater(manifest(db, key, 'organizations', from: 2, through: 1), constraintFailure);
    await manifest(db, key, 'organizations', total: 51, pages: 3, effective: 25);
    await manifest(db, key, 'dataSources', total: 2000, pages: 200);
    expect(await db.customSelect('SELECT * FROM master_dataset_manifests').get(), hasLength(2));
  });

  test('typed payload requires correct manifest and unique exact record ID', () async {
    final key = generation(scope());
    await partition(db, scope());
    await bundle(db, key);
    await expectLater(orgRecord(db, key), constraintFailure);
    await manifest(db, key, 'vehicleModels');
    await expectLater(orgRecord(db, key, kind: 'vehicleModels'), constraintFailure);
    await manifest(db, key, 'organizations', total: 2);
    await orgRecord(db, key, id: 'A');
    await orgRecord(db, key, id: 'a');
    await expectLater(orgRecord(db, key, id: 'A'), constraintFailure);
    expect(await db.customSelect('SELECT * FROM master_organization_records').get(), hasLength(2));
  });

  test('payload cannot reference another generation or workspace manifest', () async {
    final key = generation(scope());
    await partition(db, scope());
    await partition(db, scope(epoch: 'epoch-b'));
    await bundle(db, key);
    await bundle(db, generation(scope(), 'g2'));
    await bundle(db, generation(scope(epoch: 'epoch-b')));
    await manifest(db, key, 'organizations', total: 1);
    await expectLater(orgRecord(db, generation(scope(), 'g2')), constraintFailure);
    await expectLater(orgRecord(db, generation(scope(epoch: 'epoch-b'))), constraintFailure);
    await orgRecord(db, key);
  });

  test('typed reference columns preserve null false and microsecond timestamps', () async {
    final key = generation(scope());
    await partition(db, scope());
    await bundle(db, key);
    await manifest(db, key, 'vehicleModels', total: 1);
    await manifest(db, key, 'vehicleTypes', total: 1);
    await manifest(db, key, 'dataSources', total: 1);
    await db.customStatement(
      'INSERT INTO master_vehicle_model_records VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [...key, 'vehicleModels', 'm', 'Brand', 'Model', 0, -1.25, null, 0.0, 1767225600123456],
    );
    await db.customStatement(
      'INSERT INTO master_vehicle_type_records VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [...key, 'vehicleTypes', 't', 'T', 'Type', 0, '', null],
    );
    await db.customStatement(
      'INSERT INTO master_data_source_records VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [...key, 'dataSources', 's', 'Source', 'S', 'fixture-other', null],
    );
    final model = await db.customSelect('SELECT * FROM master_vehicle_model_records').getSingle();
    expect(model.read<int>('active'), 0);
    expect(model.read<double>('tank_capacity_l'), -1.25);
    expect(model.data['default_low_percent'], isNull);
    expect(model.read<double>('default_reserve_l'), 0.0);
    expect(model.read<int>('created_at_us'), 1767225600123456);
    final type = await db.customSelect('SELECT * FROM master_vehicle_type_records').getSingle();
    expect(type.read<String>('marker'), '');
    expect(type.data['created_at_us'], isNull);
    final source = await db.customSelect('SELECT * FROM master_data_source_records').getSingle();
    expect(source.read<String>('source_type'), 'fixture-other');
  });

  test('payload checks reject bad flag blank and oversized text', () async {
    final key = generation(scope());
    await partition(db, scope());
    await bundle(db, key);
    await manifest(db, key, 'organizations', total: 1);
    await expectLater(orgRecord(db, key, active: 2), constraintFailure);
    await expectLater(orgRecord(db, key, name: ' '), constraintFailure);
    await expectLater(orgRecord(db, key, name: 'é' * 513), constraintFailure);
    await orgRecord(db, key, name: 'é' * 512);
  });

  test('one pointer per workspace and exact referenced bundle', () async {
    final key = generation(scope());
    await partition(db, scope());
    await partition(db, scope(group: 'group-b'));
    await partition(db, scope(epoch: 'epoch-b'));
    await bundle(db, key);
    for (final other in [generation(scope(group: 'group-b')), generation(scope(epoch: 'epoch-b'))]) {
      await expectLater(activate(db, other), constraintFailure);
    }
    // Deliberate schema-only insertion: FK is not a completeness gate.
    await activate(db, key);
    await bundle(db, generation(scope(), 'g2'));
    await expectLater(activate(db, generation(scope(), 'g2')), constraintFailure);
    await expectLater(db.customStatement('DELETE FROM master_bundle_generations WHERE generation_id = ?', ['g1']),
        constraintFailure);
    expect(await db.customSelect('SELECT * FROM active_master_bundles').get(), hasLength(1));
  });

  test('fixture transaction failure rolls back pointer and newly inserted rows', () async {
    final key = generation(scope());
    await partition(db, scope());
    await bundle(db, key);
    await activate(db, key);
    final next = generation(scope(), 'g2');
    await expectLater(db.transaction(() async {
      await bundle(db, next);
      await manifest(db, next, 'organizations', total: 1);
      await orgRecord(db, next);
      await db.customStatement('UPDATE active_master_bundles SET generation_id = ?', ['g2']);
      await orgRecord(db, next); // duplicate
    }), constraintFailure);
    expect((await db.customSelect('SELECT generation_id FROM active_master_bundles').getSingle())
        .read<String>('generation_id'), 'g1');
    expect(await db.customSelect('SELECT * FROM master_bundle_generations').get(), hasLength(1));
    expect(await db.customSelect('SELECT * FROM master_dataset_manifests').get(), isEmpty);
    expect(await db.customSelect('SELECT * FROM master_organization_records').get(), isEmpty);
  });

  test('absence check requires empty scope rather than merely missing pointer', () async {
    final selected = fixturePartition();
    await db.transaction(() async {
      await MasterFixtureIntegrity.requireBinding(db, selected);
      await MasterFixtureIntegrity.requireAbsent(db, selected);
      await partition(db, scope());
      await expectLater(MasterFixtureIntegrity.requireAbsent(db, selected), throwsStateError);
      await MasterFixtureIntegrity.requireAbsent(db, fixturePartition(epoch: 'epoch-b'));
    });
  });

  test('orphan payload in intentionally damaged synthetic DB cannot be treated as absent', () async {
    final selected = fixturePartition();
    // Explicit corruption fixture only. Do not disable FK in any owner.
    await db.customSelect('SELECT * FROM master_fixture_identity').getSingle();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await orgRecord(db, generation(scope()));
    await expectLater(MasterFixtureIntegrity.requireAbsent(db, selected), throwsStateError);
    await expectLater(MasterFixtureIntegrity.requireBinding(db, selected), throwsStateError);
    await db.customStatement('PRAGMA foreign_keys = ON');
    await expectLater(MasterFixtureIntegrity.requireBinding(db, selected), throwsStateError);
    expect(await db.customSelect('SELECT * FROM master_organization_records').get(), hasLength(1));
  });

  test('changed user version and missing singleton fail binding verification', () async {
    final selected = fixturePartition();
    await MasterFixtureIntegrity.requireBinding(db, selected);
    await db.customStatement('PRAGMA user_version = 2');
    await expectLater(MasterFixtureIntegrity.requireBinding(db, selected), throwsStateError);
    await db.customStatement('PRAGMA user_version = 1');
    await db.customStatement('DELETE FROM master_fixture_identity');
    await expectLater(MasterFixtureIntegrity.requireBinding(db, selected), throwsStateError);
    expect(await db.customSelect('SELECT * FROM master_fixture_identity').get(), isEmpty);
  });

  test('shared reconstruction refuses generation with incomplete manifest set', () async {
    final key = generation(scope());
    final id = MasterBundleIdentity(partition: fixturePartition(), generationId: 'g1');
    await partition(db, scope());
    await bundle(db, key);
    await manifest(db, key, 'organizations');
    await activate(db, key);
    await expectLater(db.transaction(() async {
      await MasterFixtureIntegrity.requireBinding(db, id.partition);
      return MasterFixtureBundleReader.reconstruct(db, id, guard: () {});
    }), throwsStateError);
    expect(await db.customSelect('SELECT * FROM active_master_bundles').get(), hasLength(1));
  });

  test('shared reconstruction rejects incorrect persisted payload count', () async {
    final key = generation(scope());
    final id = MasterBundleIdentity(partition: fixturePartition(), generationId: 'g1');
    await partition(db, scope());
    await bundle(db, key);
    for (final kind in MasterDatasetKind.values) {
      await manifest(db, key, kind.name,
          total: kind == MasterDatasetKind.organizations ? 1 : 0);
    }
    await expectLater(db.transaction(() =>
        MasterFixtureBundleReader.reconstruct(db, id, guard: () {})), throwsStateError);
    expect(await db.customSelect('SELECT * FROM master_dataset_manifests').get(), hasLength(4));
  });

  test('shared reconstruction honors guard during query traversal', () async {
    final key = generation(scope());
    final id = MasterBundleIdentity(partition: fixturePartition(), generationId: 'g1');
    await partition(db, scope());
    await bundle(db, key);
    for (final kind in MasterDatasetKind.values) {
      await manifest(db, key, kind.name);
    }
    var calls = 0;
    await expectLater(db.transaction(() =>
        MasterFixtureBundleReader.reconstruct(db, id, guard: () {
          if (++calls == 3) throw StateError('fixture guard revoked');
        })), throwsStateError);
    expect(calls, 3);
    final result = await db.transaction(() =>
        MasterFixtureBundleReader.reconstruct(db, id, guard: () {}));
    expect(result.datasets.length, 4);
    expect(result.datasets.values.every((d) => d.rows.isEmpty), isTrue);
  });
}
