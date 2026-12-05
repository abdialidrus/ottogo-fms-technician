import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import '../../../core/storage/domain/storage_identity.dart';
import '../../../core/storage/domain/store_lifecycle_models.dart';

part 'master_bundle_database.g.dart';

/// Isolated M10.4 schema rehearsal. Only an ephemeral memory DB with a
/// fixed fabricated account/store. No file opener, actual session, legacy
/// migration, external executor, native key or operational registration.
@DriftDatabase(include: {'master_bundle_schema.drift'})
final class MasterBundleDatabase extends _$MasterBundleDatabase {
  MasterBundleDatabase._(QueryExecutor executor) : super(executor);

  factory MasterBundleDatabase.syntheticMemory() =>
      MasterBundleDatabase._(NativeDatabase.memory(
        logStatements: false,
        setup: (database) => database.execute('PRAGMA foreign_keys = ON'),
      ));

  static AccountStoreBinding get fixtureBinding => AccountStoreBinding(
    owner: AccountStoreIdentity(
      environment: StorageEnvironment.development,
      apiBase: Uri.parse('https://master-fixture.example.invalid/api/'),
      accountId: 'synthetic-master-a',
    ),
    storeId: StoreId('aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'),
  );

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      final binding = fixtureBinding;
      await transaction(() async {
        await migrator.createAll();
        await customStatement(
          'INSERT INTO master_fixture_identity '
          '(singleton, store_id, environment, api_base, account_id, schema_version) '
          'VALUES (1, ?, ?, ?, ?, 1)',
          [binding.storeId.value, binding.owner.environment.name,
            binding.owner.apiBase.toString(), binding.owner.accountId],
        );
      });
    },
    onUpgrade: (_, from, to) async {
      throw StateError('Unsupported master fixture migration.');
    },
    beforeOpen: (_) async {
      final fk = await customSelect('PRAGMA foreign_keys').getSingle();
      if (fk.read<int>('foreign_keys') != 1 ||
          (await customSelect('PRAGMA foreign_key_check').get()).isNotEmpty) {
        throw StateError('Master fixture foreign key enforcement required.');
      }
      final identity = await customSelect(
        'SELECT * FROM master_fixture_identity',
      ).getSingle();
      final binding = fixtureBinding;
      if (identity.read<int>('singleton') != 1 ||
          identity.read<String>('store_id') != binding.storeId.value ||
          identity.read<String>('environment') != binding.owner.environment.name ||
          identity.read<String>('api_base') != binding.owner.apiBase.toString() ||
          identity.read<String>('account_id') != binding.owner.accountId ||
          identity.read<int>('schema_version') != schemaVersion) {
        throw StateError('Master fixture identity mismatch.');
      }
    },
  );
}
