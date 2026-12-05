import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import '../domain/storage_identity.dart';
import '../domain/store_lifecycle_models.dart';
import 'raw_sentinel_verifier.dart';

part 'candidate_schema_database.g.dart';

/// Schema-only isolated fixture. The only public constructor creates an
/// ephemeral in-memory DB with fixed synthetic identity. No persistent
/// plaintext DB, operational file opener, real identity or DI registration.
/// Native encrypted persistence requires the separate verified opening path.
@DriftDatabase(include: {'candidate_schema.drift'})
final class CandidateSchemaDatabase extends _$CandidateSchemaDatabase {
  CandidateSchemaDatabase._(QueryExecutor executor) : super(executor);

  factory CandidateSchemaDatabase.syntheticMemory() =>
      CandidateSchemaDatabase._(NativeDatabase.memory(
        logStatements: false,
        setup: (database) => database.execute('PRAGMA foreign_keys = ON'),
      ));

  static AccountStoreBinding get fixtureBinding => AccountStoreBinding(
    owner: AccountStoreIdentity(
      environment: StorageEnvironment.development,
      apiBase: Uri.parse('https://schema-fixture.example.invalid/api/'),
      accountId: 'synthetic-schema-fixture',
    ),
    storeId: StoreId('0123456789abcdef0123456789abcdef'),
  );

  @override
  int get schemaVersion => CandidateSchemaVersion.schema;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      // Only the private in-memory fixture path can reach creation.
      final binding = fixtureBinding;
      await transaction(() async {
        await migrator.createAll();
        await customStatement(
          'INSERT INTO store_identity '
          '(singleton, store_id, environment, api_base, account_id, '
          'format_version, schema_version) VALUES (1, ?, ?, ?, ?, ?, ?)',
          [
            binding.storeId.value,
            binding.owner.environment.name,
            binding.owner.apiBase.toString(),
            binding.owner.accountId,
            CandidateSchemaVersion.format,
            schemaVersion,
          ],
        );
      });
    },
    onUpgrade: (_, from, to) async {
      // No migration from a historical operational version is approved.
      // Never drop/recreate or implicitly downgrade an existing DB.
      throw StateError('Unsupported candidate schema migration.');
    },
    beforeOpen: (_) async {
      final fk = await customSelect('PRAGMA foreign_keys').getSingle();
      if (fk.read<int>('foreign_keys') != 1) {
        throw StateError('Foreign key enforcement is required.');
      }
      final violations = await customSelect('PRAGMA foreign_key_check').get();
      if (violations.isNotEmpty) {
        throw StateError('Candidate schema integrity check failed.');
      }
    },
  );
}
