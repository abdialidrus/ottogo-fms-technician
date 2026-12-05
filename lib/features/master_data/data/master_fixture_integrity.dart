import 'package:drift/drift.dart';

import '../domain/master_bundle.dart';
import 'master_bundle_database.dart';

/// Read-only checks for the isolated memory fixture. Must be called inside
/// the owner's serialized transaction; no operational opener or repair.
abstract final class MasterFixtureIntegrity {
  static Future<void> requireBinding(
    MasterBundleDatabase db, MasterBundlePartition partition,
  ) async {
    final binding = MasterBundleDatabase.fixtureBinding;
    if (partition.binding != binding) {
      throw StateError('Foreign master fixture binding.');
    }
    final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    final identity = await db.customSelect(
      'SELECT * FROM master_fixture_identity LIMIT 2',
    ).getSingle();
    final data = identity.data;
    bool exactInt(Object? value, int expected) => value is int && value == expected;
    if (!exactInt(fk.data['foreign_keys'], 1) ||
        !exactInt(version.data['user_version'], db.schemaVersion) ||
        !exactInt(data['singleton'], 1) ||
        !exactInt(data['schema_version'], db.schemaVersion) ||
        data['store_id'] != binding.storeId.value ||
        data['environment'] != binding.owner.environment.name ||
        data['api_base'] != binding.owner.apiBase.toString() ||
        data['account_id'] != binding.owner.accountId ||
        (await db.customSelect(
          'SELECT 1 AS violation FROM pragma_foreign_key_check LIMIT 1',
        ).get()).isNotEmpty) {
      throw StateError('Master fixture integrity check failed.');
    }
  }

  /// In this atomic fixture no committed partition, generation, manifest
  /// or payload can exist without an active pointer. Bound each existence
  /// query; even orphan payload under damaged FKs is not absence.
  static Future<void> requireAbsent(
    MasterBundleDatabase db, MasterBundlePartition partition,
  ) async {
    if (partition.binding != MasterBundleDatabase.fixtureBinding) {
      throw StateError('Foreign master fixture binding.');
    }
    final key = [
      partition.binding.storeId.value, partition.workspace.organizationId,
      partition.workspace.groupId, partition.workspace.epoch,
    ];
    for (final table in const [
      'active_master_bundles', 'master_workspace_partitions',
      'master_bundle_generations', 'master_dataset_manifests',
      'master_organization_records', 'master_vehicle_model_records',
      'master_vehicle_type_records', 'master_data_source_records',
    ]) {
      final rows = await db.customSelect(
        'SELECT 1 AS present FROM $table WHERE store_id = ? '
        'AND organization_id = ? AND group_id = ? AND entitlement_epoch = ? LIMIT 1',
        variables: key.map(Variable<String>.new).toList(),
      ).get();
      if (rows.isNotEmpty) throw StateError('Master fixture absence unconfirmed.');
    }
  }
}
