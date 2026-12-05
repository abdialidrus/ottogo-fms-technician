import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/storage/data/candidate_schema_database.dart';
import 'package:ottogo_fms_technician/core/storage/data/raw_sentinel_verifier.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:sqlite3/sqlite3.dart';

final binding = CandidateSchemaDatabase.fixtureBinding;
String get storeId => binding.storeId.value;

Future<void> partition(CandidateSchemaDatabase db, String group,
    String epoch) => db.customStatement(
  'INSERT INTO workspace_partitions VALUES (?, ?, ?, ?)',
  [storeId, 'org-a', group, epoch],
);

Future<void> generation(CandidateSchemaDatabase db, String group,
    String epoch, String id, {String coverage = 'partial', int count = 0}) =>
    db.customStatement(
      'INSERT INTO dataset_generations VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [storeId, 'org-a', group, epoch, 'synthetic', id, coverage, count, 0],
    );

Future<void> activate(CandidateSchemaDatabase db, String group,
    String epoch, String id) => db.customStatement(
  'INSERT INTO active_dataset_generations VALUES (?, ?, ?, ?, ?, ?)',
  [storeId, 'org-a', group, epoch, 'synthetic', id],
);

void main() {
  group('generated candidate schema (synthetic in-memory only)', () {
    late CandidateSchemaDatabase db;
    setUp(() => db = CandidateSchemaDatabase.syntheticMemory());
    tearDown(() => db.close());

    test('creation seeds exactly one identity and enables foreign keys', () async {
      final row = await db.customSelect('SELECT * FROM store_identity').getSingle();
      expect(row.read<String>('store_id'), storeId);
      expect(row.read<String>('account_id'), binding.owner.accountId);
      expect(row.read<String>('api_base'), binding.owner.apiBase.toString());
      expect(row.read<int>('format_version'), CandidateSchemaVersion.format);
      expect(row.read<int>('schema_version'), CandidateSchemaVersion.schema);
      final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
      expect(fk.read<int>('foreign_keys'), 1);
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), CandidateSchemaVersion.schema);
    });

    test('singleton rejects a second identity', () async {
      await db.customSelect('SELECT * FROM store_identity').getSingle();
      await expectLater(db.customStatement(
        'INSERT INTO store_identity VALUES (2, ?, ?, ?, ?, 1, 1)',
        ['f' * 32, 'development', 'https://other.example.invalid/api/', 'other'],
      ), throwsA(isA<SqliteException>()));
      expect(await db.customSelect('SELECT * FROM store_identity').get(),
          hasLength(1));
    });

    test('workspace cannot reference a different account store', () async {
      await expectLater(db.customStatement(
        'INSERT INTO workspace_partitions VALUES (?, ?, ?, ?)',
        ['f' * 32, 'org-a', 'group-a', 'epoch-a'],
      ), throwsA(isA<SqliteException>()));
      expect(await db.customSelect('SELECT * FROM workspace_partitions').get(),
          isEmpty);
    });

    test('generation requires the exact workspace and epoch', () async {
      await partition(db, 'group-a', 'epoch-a');
      await expectLater(generation(db, 'group-b', 'epoch-a', 'g1'),
          throwsA(isA<SqliteException>()));
      await expectLater(generation(db, 'group-a', 'epoch-b', 'g1'),
          throwsA(isA<SqliteException>()));
      await generation(db, 'group-a', 'epoch-a', 'g1');
      expect(await db.customSelect('SELECT * FROM dataset_generations').get(),
          hasLength(1));
    });

    test('active generation cannot cross group, epoch or dataset', () async {
      await partition(db, 'group-a', 'epoch-a');
      await partition(db, 'group-b', 'epoch-a');
      await partition(db, 'group-a', 'epoch-b');
      await generation(db, 'group-a', 'epoch-a', 'g1');
      await expectLater(activate(db, 'group-b', 'epoch-a', 'g1'),
          throwsA(isA<SqliteException>()));
      await expectLater(activate(db, 'group-a', 'epoch-b', 'g1'),
          throwsA(isA<SqliteException>()));
      await expectLater(db.customStatement(
        'INSERT INTO active_dataset_generations VALUES (?, ?, ?, ?, ?, ?)',
        [storeId, 'org-a', 'group-a', 'epoch-a', 'other', 'g1'],
      ), throwsA(isA<SqliteException>()));
      await activate(db, 'group-a', 'epoch-a', 'g1');
      expect(await db.customSelect('SELECT * FROM active_dataset_generations').get(),
          hasLength(1));
    });

    test('negative counts and unsupported coverage are rejected', () async {
      await partition(db, 'group-a', 'epoch-a');
      await expectLater(generation(db, 'group-a', 'epoch-a', 'g1', count: -1),
          throwsA(isA<SqliteException>()));
      await expectLater(generation(db, 'group-a', 'epoch-a', 'g1',
          coverage: 'assumed'), throwsA(isA<SqliteException>()));
      expect(await db.customSelect('SELECT * FROM dataset_generations').get(),
          isEmpty);
    });

    test('referenced generation cannot be deleted', () async {
      await partition(db, 'group-a', 'epoch-a');
      await generation(db, 'group-a', 'epoch-a', 'g1');
      await activate(db, 'group-a', 'epoch-a', 'g1');
      await expectLater(db.customStatement('DELETE FROM dataset_generations'),
          throwsA(isA<SqliteException>()));
      expect(await db.customSelect('SELECT * FROM dataset_generations').get(),
          hasLength(1));
    });

    test('failed transaction preserves prior active generation', () async {
      await partition(db, 'group-a', 'epoch-a');
      await generation(db, 'group-a', 'epoch-a', 'g1');
      await activate(db, 'group-a', 'epoch-a', 'g1');
      await expectLater(db.transaction(() async {
        await generation(db, 'group-a', 'epoch-a', 'g2');
        await db.customStatement(
          'UPDATE active_dataset_generations SET generation_id = ?',
          ['g2'],
        );
        await generation(db, 'group-a', 'epoch-a', 'bad', count: -1);
      }), throwsA(isA<SqliteException>()));
      final active = await db.customSelect('SELECT generation_id FROM '
          'active_dataset_generations').getSingle();
      expect(active.read<String>('generation_id'), 'g1');
      final generations = await db.customSelect('SELECT generation_id FROM '
          'dataset_generations').get();
      expect(generations.map((r) => r.read<String>('generation_id')), ['g1']);
    });
  });

  group('raw sentinel contract (synthetic in-memory only)', () {
    late Database raw;
    const verifier = RawSentinelVerifier();
    setUp(() {
      raw = sqlite3.openInMemory();
      // Deliberately minimal shape to exercise defensive reader, not a
      // substitute for generated DDL or evidence of encryption.
      raw.execute('CREATE TABLE store_identity (singleton, store_id, '
          'environment, api_base, account_id, format_version, schema_version)');
      raw.execute('PRAGMA user_version = 1');
      raw.execute('INSERT INTO store_identity VALUES (1, ?, ?, ?, ?, 1, 1)', [
        storeId, binding.owner.environment.name, binding.owner.apiBase.toString(),
        binding.owner.accountId,
      ]);
    });
    tearDown(() => raw.close());

    test('exact identity and versions match', () {
      final result = verifier.verify(raw, binding);
      expect(result, isA<Ok<StoreSentinel>>());
    });

    test('wrong account and wrong versions fail closed', () {
      raw.execute("UPDATE store_identity SET account_id = 'other'");
      expect(verifier.verify(raw, binding), isA<Err<StoreSentinel>>());
      raw.execute('UPDATE store_identity SET account_id = ?, format_version = 2',
          [binding.owner.accountId]);
      expect(verifier.verify(raw, binding), isA<Err<StoreSentinel>>());
      raw.execute('UPDATE store_identity SET format_version = 1, schema_version = 2');
      expect(verifier.verify(raw, binding), isA<Err<StoreSentinel>>());
      raw.execute('UPDATE store_identity SET schema_version = 1');
      raw.execute('PRAGMA user_version = 2');
      expect(verifier.verify(raw, binding), isA<Err<StoreSentinel>>());
      expect(raw.select('PRAGMA user_version').single.values.single, 2);
    });

    test('numeric values with noninteger storage class fail closed', () {
      // The deliberately unconstrained raw table preserves REAL values.
      raw.execute('UPDATE store_identity SET format_version = 1.0');
      expect(raw.select('SELECT typeof(format_version) AS storage_type '
          'FROM store_identity').single['storage_type'], 'real');
      expect(verifier.verify(raw, binding), isA<Err<StoreSentinel>>());
      raw.execute('UPDATE store_identity SET format_version = 1, '
          'schema_version = 1.0');
      expect(verifier.verify(raw, binding), isA<Err<StoreSentinel>>());
      raw.execute('UPDATE store_identity SET schema_version = 1, singleton = 1.0');
      expect(verifier.verify(raw, binding), isA<Err<StoreSentinel>>());
    });

    test('duplicate, missing or unreadable sentinel is rejected without repair', () {
      raw.execute('INSERT INTO store_identity SELECT * FROM store_identity');
      expect(verifier.verify(raw, binding), isA<Err<StoreSentinel>>());
      expect(raw.select('SELECT * FROM store_identity'), hasLength(2));
      raw.execute('DELETE FROM store_identity');
      expect(verifier.verify(raw, binding), isA<Err<StoreSentinel>>());
      expect(raw.select('SELECT * FROM store_identity'), isEmpty);
      raw.execute('DROP TABLE store_identity');
      expect(verifier.verify(raw, binding), isA<Err<StoreSentinel>>());
      expect(raw.select("SELECT name FROM sqlite_schema WHERE name = 'store_identity'"),
          isEmpty);
    });
  });
}
