import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import '../../../core/storage/domain/storage_identity.dart';
import '../domain/fuel_candidate_snapshot.dart';

part 'fuel_candidate_database.g.dart';

/// Isolated M10.6 schema rehearsal. Only an ephemeral memory DB with a
/// fixed fabricated account/store. No file opener, actual session, legacy
/// migration, external executor, native key or operational registration.
@DriftDatabase(include: {'fuel_candidate_schema.drift'})
final class FuelCandidateDatabase extends _$FuelCandidateDatabase {
  FuelCandidateDatabase._(QueryExecutor executor) : super(executor);

  factory FuelCandidateDatabase.syntheticMemory() =>
      FuelCandidateDatabase._(NativeDatabase.memory(
        logStatements: false,
        setup: (database) => database.execute('PRAGMA foreign_keys = ON'),
      ));

  static AccountStoreBinding get fixtureBinding =>
      FuelCandidatePartition.fixtureBinding;

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      final binding = fixtureBinding;
      await transaction(() async {
        await migrator.createAll();
        await customStatement(
          'INSERT INTO fuel_fixture_identity '
          '(singleton, store_id, environment, api_base, account_id, schema_version) '
          'VALUES (1, ?, ?, ?, ?, 1)',
          [binding.storeId.value, binding.owner.environment.name,
            binding.owner.apiBase.toString(), binding.owner.accountId],
        );
      });
    },
    onUpgrade: (_, from, to) async {
      throw StateError('Unsupported fuel fixture migration.');
    },
    beforeOpen: (_) async {
      final fk = await customSelect('PRAGMA foreign_keys').getSingle();
      if (fk.read<int>('foreign_keys') != 1 ||
          (await customSelect('PRAGMA foreign_key_check').get()).isNotEmpty) {
        throw StateError('Fuel fixture foreign key enforcement required.');
      }
      final identity = await customSelect(
        'SELECT * FROM fuel_fixture_identity',
      ).getSingle();
      final binding = fixtureBinding;
      if (identity.read<int>('singleton') != 1 ||
          identity.read<String>('store_id') != binding.storeId.value ||
          identity.read<String>('environment') != binding.owner.environment.name ||
          identity.read<String>('api_base') != binding.owner.apiBase.toString() ||
          identity.read<String>('account_id') != binding.owner.accountId ||
          identity.read<int>('schema_version') != schemaVersion) {
        throw StateError('Fuel fixture identity mismatch.');
      }
    },
  );
}
