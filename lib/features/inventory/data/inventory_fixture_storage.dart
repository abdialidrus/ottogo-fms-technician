import 'package:drift/drift.dart';

import '../domain/inventory_candidate_generation.dart';
import '../domain/inventory_candidate_limits.dart';
import '../domain/inventory_candidate_rows.dart';
import 'inventory_candidate_database.dart';
import 'inventory_fixture_codec.dart';

/// Fixture-only relational operations. The caller owns a serialized
/// transaction and supplies its current-admission guard. Not a public store.
abstract final class InventoryFixtureStorage {
  static const _scope = 'store_id = ? AND organization_id = ? AND group_id = ? AND entitlement_epoch = ?';
  static const _kind = '$_scope AND inventory_kind = ?';
  static const _gen = '$_kind AND generation_id = ?';
  static const _record = '$_gen AND record_id = ?';

  static String _manifest(InventoryGenerationKind kind) => switch (kind) {
    InventoryGenerationKind.vehicle => 'inventory_vehicle_manifests',
    InventoryGenerationKind.gps => 'inventory_gps_manifests',
  };
  static String _payload(InventoryGenerationKind kind) => switch (kind) {
    InventoryGenerationKind.vehicle => 'inventory_vehicle_records',
    InventoryGenerationKind.gps => 'inventory_gps_records',
  };
  static List<String> _tables(InventoryGenerationKind kind) => [
    'active_inventory_generations', 'inventory_generations', _manifest(kind), _payload(kind),
    if (kind == InventoryGenerationKind.vehicle) 'inventory_vehicle_groups'
    else 'inventory_unassigned_evidence',
  ];

  static Future<void> requireBinding(InventoryCandidateDatabase db,
    InventoryCandidatePartition partition, void Function() guard,
  ) async {
    guard();
    final binding = InventoryCandidateDatabase.fixtureBinding;
    if (partition.binding != binding) InventoryFixtureCodec.invalid();
    final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
    guard();
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    guard();
    final row = await db.customSelect('SELECT * FROM inventory_fixture_identity LIMIT 2').getSingle();
    guard();
    bool exact(Map<String, Object?> data, String key, int expected) =>
        data[key] is int && data[key] == expected;
    if (!exact(fk.data, 'foreign_keys', 1) || !exact(version.data, 'user_version', db.schemaVersion) ||
        !exact(row.data, 'singleton', 1) || !exact(row.data, 'schema_version', db.schemaVersion) ||
        row.data['store_id'] != binding.storeId.value ||
        row.data['environment'] != binding.owner.environment.name ||
        row.data['api_base'] != binding.owner.apiBase.toString() ||
        row.data['account_id'] != binding.owner.accountId) InventoryFixtureCodec.invalid();
    final violations = await db.customSelect(
      'SELECT 1 AS violation FROM pragma_foreign_key_check LIMIT 1',
    ).get();
    guard();
    if (violations.isNotEmpty) InventoryFixtureCodec.invalid();
  }

  static Future<int> _count(InventoryCandidateDatabase db, String table,
    String predicate, List<String> key, void Function() guard,
  ) async {
    guard();
    final row = await db.customSelect('SELECT COUNT(*) AS n FROM $table WHERE $predicate',
      variables: key.map(Variable<String>.new).toList()).getSingle();
    guard();
    final count = InventoryFixtureCodec.requiredValue<int>(row.data, 'n');
    if (count < 0) InventoryFixtureCodec.invalid();
    return count;
  }

  static Future<String?> pointer(InventoryCandidateDatabase db,
    InventoryCandidatePartition partition, InventoryGenerationKind kind, void Function() guard,
  ) async {
    guard();
    final row = await db.customSelect(
      'SELECT generation_id FROM active_inventory_generations WHERE $_kind',
      variables: InventoryFixtureCodec.kindKey(partition, kind).map(Variable<String>.new).toList(),
    ).getSingleOrNull();
    guard();
    return row == null ? null : InventoryCandidateLimits.id(
      InventoryFixtureCodec.requiredValue<String>(row.data, 'generation_id'));
  }

  /// Shared workspace row is not itself evidence of a generation.
  static Future<void> requireAbsent(InventoryCandidateDatabase db,
    InventoryCandidatePartition partition, InventoryGenerationKind kind, void Function() guard,
  ) async {
    for (final table in _tables(kind)) {
      guard();
      final rows = await db.customSelect('SELECT 1 AS present FROM $table WHERE $_kind LIMIT 1',
        variables: InventoryFixtureCodec.kindKey(partition, kind).map(Variable<String>.new).toList()).get();
      guard();
      if (rows.isNotEmpty) InventoryFixtureCodec.invalid();
    }
  }

  static Future<bool> exists(InventoryCandidateDatabase db,
    InventoryGenerationIdentity id, void Function() guard,
  ) async => await _count(db, 'inventory_generations', _gen,
      InventoryFixtureCodec.generationKey(id), guard) != 0;

  static Future<int> generationCount(InventoryCandidateDatabase db,
    InventoryCandidatePartition partition, InventoryGenerationKind kind, void Function() guard,
  ) => _count(db, 'inventory_generations', _kind, InventoryFixtureCodec.kindKey(partition, kind), guard);

  static Future<int> recordCount(InventoryCandidateDatabase db,
    InventoryCandidatePartition partition, InventoryGenerationKind kind, void Function() guard,
  ) => _count(db, _payload(kind), _kind, InventoryFixtureCodec.kindKey(partition, kind), guard);

  static Future<int> evidenceCount(InventoryCandidateDatabase db,
    InventoryCandidatePartition partition, InventoryGenerationKind kind, void Function() guard,
  ) => _count(db, kind == InventoryGenerationKind.vehicle ? 'inventory_vehicle_groups' :
      'inventory_unassigned_evidence', _kind, InventoryFixtureCodec.kindKey(partition, kind), guard);

  static Future<void> _insert(InventoryCandidateDatabase db, String table,
    Map<String, Object?> fields, void Function() guard,
  ) async {
    guard();
    final placeholders = List.filled(fields.length, '?').join(', ');
    await db.customStatement('INSERT INTO $table (${fields.keys.join(', ')}) VALUES ($placeholders)',
      fields.values.toList());
    guard();
  }

  static Future<void> insertGeneration(InventoryCandidateDatabase db,
    InventoryCandidateGeneration generation, void Function() guard,
  ) async {
    final id = generation.identity;
    final key = Map<String, Object?>.fromIterables(
      InventoryFixtureCodec.keyColumns, InventoryFixtureCodec.generationKey(id));
    guard();
    await db.customStatement(
      'INSERT INTO inventory_workspace_partitions (store_id, organization_id, group_id, entitlement_epoch) '
      'VALUES (?, ?, ?, ?) ON CONFLICT (store_id, organization_id, group_id, entitlement_epoch) DO NOTHING',
      InventoryFixtureCodec.scopeKey(id.partition));
    guard();
    await _insert(db, 'inventory_generations', key, guard);
    await _insert(db, _manifest(id.kind), {...key, ...InventoryFixtureCodec.manifestFields(generation)}, guard);
    switch (generation) {
      case InventoryVehicleGeneration v:
        for (final row in v.rows) {
          await _insert(db, 'inventory_vehicle_records', {...key, ...InventoryFixtureCodec.vehicleFields(row)}, guard);
          for (var i = 0; i < row.groupIds.length; i++) {
            await _insert(db, 'inventory_vehicle_groups', {...key, 'record_id': row.id,
              'member_group_id': row.groupIds[i], 'position': i}, guard);
          }
        }
      case InventoryGpsGeneration g:
        for (final row in g.rows) {
          await _insert(db, 'inventory_gps_records', {...key, ...InventoryFixtureCodec.gpsFields(row)}, guard);
        }
        for (final evidence in g.unassigned) {
          await _insert(db, 'inventory_unassigned_evidence', {...key, 'record_id': evidence.deviceId,
            'active': InventoryFixtureCodec.bit(evidence.active)}, guard);
        }
    }
  }

  static Future<void> switchPointer(InventoryCandidateDatabase db,
    InventoryGenerationIdentity next, String? previous, void Function() guard,
  ) async {
    guard();
    if (previous == null) {
      await _insert(db, 'active_inventory_generations', Map<String, Object?>.fromIterables(
        InventoryFixtureCodec.keyColumns, InventoryFixtureCodec.generationKey(next)), guard);
    } else {
      await db.customStatement('UPDATE active_inventory_generations SET generation_id = ? '
        'WHERE $_kind AND generation_id = ?',
        [next.generationId, ...InventoryFixtureCodec.kindKey(next.partition, next.kind), previous]);
      guard();
    }
    if (await pointer(db, next.partition, next.kind, guard) != next.generationId) {
      InventoryFixtureCodec.invalid();
    }
    guard();
  }

  static Future<List<QueryRow>> _batch(InventoryCandidateDatabase db, String table,
    List<String> key, int offset, int count, void Function() guard,
  ) async {
    final remaining = count - offset;
    final size = remaining < 50 ? remaining : 50;
    guard();
    final rows = await db.customSelect('SELECT * FROM $table WHERE $_gen ORDER BY record_id LIMIT ? OFFSET ?',
      variables: [...key.map(Variable<String>.new), Variable<int>(size), Variable<int>(offset)]).get();
    guard();
    if (rows.length != size) InventoryFixtureCodec.invalid();
    return rows;
  }

  static Future<InventoryCandidateGeneration> reconstruct(InventoryCandidateDatabase db,
    InventoryGenerationIdentity id, void Function() guard,
  ) async {
    guard();
    if (id.partition.binding != InventoryCandidateDatabase.fixtureBinding) InventoryFixtureCodec.invalid();
    final key = InventoryFixtureCodec.generationKey(id);
    if (await _count(db, 'inventory_generations', _gen, key, guard) != 1) InventoryFixtureCodec.invalid();
    final raw = await db.customSelect('SELECT * FROM ${_manifest(id.kind)} WHERE $_gen LIMIT 2',
      variables: key.map(Variable<String>.new).toList()).getSingle();
    guard();
    var bytes = 0;
    void measure(int amount) {
      bytes += amount;
      if (bytes > InventoryCandidateLimits.maxLogicalBytes) InventoryFixtureCodec.invalid();
    }
    if (id.kind == InventoryGenerationKind.vehicle) {
      final manifest = InventoryFixtureCodec.vehicleManifest(raw.data, id);
      final count = await _count(db, _payload(id.kind), _gen, key, guard);
      if (count != manifest.recordCount) InventoryFixtureCodec.invalid();
      final groupCount = await _count(db, 'inventory_vehicle_groups', _gen, key, guard);
      if (groupCount < count || groupCount > count * InventoryCandidateLimits.maxGroups) InventoryFixtureCodec.invalid();
      var groupsRead = 0;
      final rows = <InventoryVehicleRow>[];
      while (rows.length < count) {
        for (final raw in await _batch(db, _payload(id.kind), key, rows.length, count, guard)) {
          final recordId = InventoryFixtureCodec.recordId(raw.data, id);
          final groupRows = await db.customSelect(
            'SELECT * FROM inventory_vehicle_groups WHERE $_record ORDER BY position LIMIT 129',
            variables: [...key, recordId].map(Variable<String>.new).toList()).get();
          guard();
          if (groupRows.isEmpty || groupRows.length > InventoryCandidateLimits.maxGroups) InventoryFixtureCodec.invalid();
          final groups = <String>[];
          for (final member in groupRows) {
            if (InventoryFixtureCodec.recordId(member.data, id) != recordId ||
                InventoryFixtureCodec.requiredValue<int>(member.data, 'position') != groups.length) {
              InventoryFixtureCodec.invalid();
            }
            groups.add(InventoryFixtureCodec.requiredValue<String>(member.data, 'member_group_id'));
          }
          groupsRead += groups.length;
          final row = InventoryFixtureCodec.vehicle(raw.data, id, groups);
          measure(row.logicalBytes);
          rows.add(row);
        }
      }
      if (groupsRead != groupCount) InventoryFixtureCodec.invalid();
      final result = InventoryVehicleGeneration(manifest: manifest, rows: rows);
      guard();
      return result;
    }
    final manifest = InventoryFixtureCodec.gpsManifest(raw.data, id);
    final count = await _count(db, _payload(id.kind), _gen, key, guard);
    if (count != manifest.recordCount) InventoryFixtureCodec.invalid();
    final rows = <InventoryGpsRow>[];
    while (rows.length < count) {
      for (final raw in await _batch(db, _payload(id.kind), key, rows.length, count, guard)) {
        final row = InventoryFixtureCodec.gps(raw.data, id);
        measure(row.logicalBytes);
        rows.add(row);
      }
    }
    final evidenceCount = await _count(db, 'inventory_unassigned_evidence', _gen, key, guard);
    if (evidenceCount != manifest.unassignedCount) InventoryFixtureCodec.invalid();
    final evidence = <InventoryUnassignedEvidence>[];
    while (evidence.length < evidenceCount) {
      for (final raw in await _batch(db, 'inventory_unassigned_evidence', key, evidence.length, evidenceCount, guard)) {
        final member = InventoryUnassignedEvidence(deviceId: InventoryFixtureCodec.recordId(raw.data, id),
          active: InventoryFixtureCodec.flag(raw.data, 'active'));
        measure(member.logicalBytes);
        evidence.add(member);
      }
    }
    final result = InventoryGpsGeneration(manifest: manifest, rows: rows, unassigned: evidence);
    guard();
    return result;
  }
}
