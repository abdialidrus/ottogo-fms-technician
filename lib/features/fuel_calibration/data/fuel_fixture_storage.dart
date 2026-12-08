import 'package:drift/drift.dart';

import '../domain/fuel_candidate_limits.dart';
import '../domain/fuel_candidate_snapshot.dart';
import 'fuel_candidate_database.dart';

/// Relational helper for trusted fixture infrastructure only. The caller
/// owns the serialized transaction and supplies the admission guard.
abstract final class FuelFixtureStorage {
  static const scopeColumns = [
    'store_id', 'organization_id', 'group_id', 'entitlement_epoch',
  ];
  static const targetColumns = [...scopeColumns, 'vehicle_id', 'calibration_id'];
  static const snapshotColumns = [...targetColumns, 'generation_id'];
  static const targetPredicate = 'store_id = ? AND organization_id = ? AND group_id = ? AND entitlement_epoch = ? AND vehicle_id = ? AND calibration_id = ?';
  static const snapshotPredicate = '$targetPredicate AND generation_id = ?';

  static Never invalid() => throw const FormatException('Invalid fuel fixture storage.');

  static T requiredValue<T extends Object>(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value is! T) invalid();
    return value;
  }

  static T? optional<T extends Object>(Map<String, Object?> row, String key) {
    if (!row.containsKey(key)) invalid();
    final value = row[key];
    if (value == null) return null;
    if (value is! T) invalid();
    return value;
  }

  static bool flag(Map<String, Object?> row, String key) {
    final value = requiredValue<int>(row, key);
    if (value != 0 && value != 1) invalid();
    return value == 1;
  }

  static DateTime time(Map<String, Object?> row, String key) {
    final value = requiredValue<int>(row, key);
    if (value < -8640000000000000000 || value > 8640000000000000000) invalid();
    final result = DateTime.fromMicrosecondsSinceEpoch(value, isUtc: true);
    if (result.microsecondsSinceEpoch != value) invalid();
    return result;
  }

  static double number(Map<String, Object?> row, String key) =>
      FuelCandidateLimits.binary64(requiredValue<num>(row, key));

  static FuelCandidateMeasurement measurement(Map<String, Object?> row) {
    final tag = requiredValue<String>(row, 'mv_kind');
    final integer = optional<int>(row, 'mv_integer');
    final binary = optional<num>(row, 'mv_binary64');
    final num mv;
    if (tag == 'integer' && integer != null && binary == null) {
      mv = integer;
    } else if (tag == 'binary64' && integer == null && binary != null) {
      mv = FuelCandidateLimits.binary64(binary);
    } else {
      invalid();
    }
    return FuelCandidateMeasurement(mv: mv, liters: number(row, 'liters'));
  }

  static Map<String, Object?> measurementFields(FuelCandidateMeasurement m) => {
    'mv_kind': m.integerMv ? 'integer' : 'binary64',
    'mv_integer': m.integerMv ? m.mv : null,
    'mv_binary64': m.integerMv ? null : m.mv,
    'liters': m.liters,
  };

  static List<String> scopeKey(FuelCandidatePartition p) => [
    p.binding.storeId.value, p.workspace.organizationId,
    p.workspace.groupId, p.workspace.epoch,
  ];
  static List<String> targetKey(FuelCandidateTarget t) =>
      [...scopeKey(t.partition), t.vehicleId, t.calibrationId];
  static List<String> snapshotKey(FuelSnapshotIdentity id) =>
      [...targetKey(id.target), id.generationId];

  static void requireKey(Map<String, Object?> row, List<String> columns, List<String> key) {
    for (var i = 0; i < columns.length; i++) {
      if (requiredValue<String>(row, columns[i]) != key[i]) invalid();
    }
  }

  static Future<void> requireBinding(FuelCandidateDatabase db,
    FuelCandidatePartition partition, void Function() guard,
  ) async {
    guard();
    final binding = FuelCandidateDatabase.fixtureBinding;
    if (partition.binding != binding) invalid();
    final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
    guard();
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    guard();
    final row = await db.customSelect('SELECT * FROM fuel_fixture_identity LIMIT 2').getSingle();
    guard();
    if (requiredValue<int>(fk.data, 'foreign_keys') != 1 ||
        requiredValue<int>(version.data, 'user_version') != db.schemaVersion ||
        requiredValue<int>(row.data, 'singleton') != 1 ||
        requiredValue<int>(row.data, 'schema_version') != db.schemaVersion ||
        requiredValue<String>(row.data, 'store_id') != binding.storeId.value ||
        requiredValue<String>(row.data, 'environment') != binding.owner.environment.name ||
        requiredValue<String>(row.data, 'api_base') != binding.owner.apiBase.toString() ||
        requiredValue<String>(row.data, 'account_id') != binding.owner.accountId) invalid();
    final violations = await db.customSelect(
      'SELECT 1 AS violation FROM pragma_foreign_key_check LIMIT 1',
    ).get();
    guard();
    if (violations.isNotEmpty) invalid();
  }

  static Future<int> count(FuelCandidateDatabase db, String table, String predicate,
    List<String> key, void Function() guard,
  ) async {
    guard();
    final row = await db.customSelect('SELECT COUNT(*) AS n FROM $table WHERE $predicate',
      variables: key.map(Variable<String>.new).toList()).getSingle();
    guard();
    final value = requiredValue<int>(row.data, 'n');
    if (value < 0) invalid();
    return value;
  }

  static Future<String?> pointer(FuelCandidateDatabase db,
    FuelCandidateTarget target, void Function() guard,
  ) async {
    guard();
    final row = await db.customSelect(
      'SELECT * FROM active_fuel_snapshots WHERE $targetPredicate LIMIT 2',
      variables: targetKey(target).map(Variable<String>.new).toList()).getSingleOrNull();
    guard();
    if (row == null) return null;
    requireKey(row.data, targetColumns, targetKey(target));
    return FuelCandidateLimits.id(requiredValue<String>(row.data, 'generation_id'));
  }

  /// A target is created only in the first publication. A shared workspace
  /// may exist, but dangling target/snapshot/draft rows are not absence.
  static Future<void> requireAbsent(FuelCandidateDatabase db,
    FuelCandidateTarget target, void Function() guard,
  ) async {
    for (final table in [
      'fuel_targets', 'fuel_snapshots', 'fuel_snapshot_groups', 'fuel_snapshot_points',
      'active_fuel_snapshots', 'fuel_drafts', 'fuel_revisions',
      'fuel_revision_used_ids', 'fuel_revision_edits', 'active_fuel_revisions',
    ]) {
      guard();
      final rows = await db.customSelect(
        'SELECT 1 AS present FROM $table WHERE $targetPredicate LIMIT 1',
        variables: targetKey(target).map(Variable<String>.new).toList()).get();
      guard();
      if (rows.isNotEmpty) invalid();
    }
  }

  static Future<bool> exists(FuelCandidateDatabase db,
    FuelSnapshotIdentity identity, void Function() guard,
  ) async => await count(db, 'fuel_snapshots', snapshotPredicate,
      snapshotKey(identity), guard) != 0;

  static Future<void> insert(FuelCandidateDatabase db, String table,
    Map<String, Object?> fields, void Function() guard,
  ) async {
    guard();
    final placeholders = List.filled(fields.length, '?').join(', ');
    await db.customStatement('INSERT INTO $table (${fields.keys.join(', ')}) VALUES ($placeholders)',
      fields.values.toList());
    guard();
  }

  static Map<String, Object?> rootFields(FuelCandidateSnapshot s) => {
    'coverage': s.manifest.coverage.name, 'point_count': s.manifest.pointCount,
    'vehicle_from_us': s.manifest.vehicleInterval.from.microsecondsSinceEpoch,
    'vehicle_through_us': s.manifest.vehicleInterval.through.microsecondsSinceEpoch,
    'master_from_us': s.manifest.masterInterval.from.microsecondsSinceEpoch,
    'master_through_us': s.manifest.masterInterval.through.microsecondsSinceEpoch,
    'points_from_us': s.manifest.pointsInterval.from.microsecondsSinceEpoch,
    'points_through_us': s.manifest.pointsInterval.through.microsecondsSinceEpoch,
    'vehicle_active': s.vehicle.active ? 1 : 0,
    'master_vehicle_active': s.master.vehicleActive ? 1 : 0,
    'calibration_active': s.master.active ? 1 : 0,
    'tank_capacity_l': s.master.tankCapacityL,
    'created_at_us': s.master.createdAt.microsecondsSinceEpoch,
    'plate_number': s.master.plateNumber, 'vehicle_name': s.master.vehicleName,
  };

  static Future<void> insertSnapshot(FuelCandidateDatabase db,
    FuelCandidateSnapshot s, void Function() guard,
  ) async {
    final id = s.identity;
    final target = id.target;
    final key = Map<String, Object?>.fromIterables(snapshotColumns, snapshotKey(id));
    guard();
    await db.customStatement(
      'INSERT INTO fuel_workspace_partitions (store_id, organization_id, group_id, entitlement_epoch) '
      'VALUES (?, ?, ?, ?) ON CONFLICT (store_id, organization_id, group_id, entitlement_epoch) DO NOTHING',
      scopeKey(target.partition));
    guard();
    await db.customStatement(
      'INSERT INTO fuel_targets (store_id, organization_id, group_id, entitlement_epoch, vehicle_id, calibration_id) '
      'VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT (store_id, organization_id, group_id, entitlement_epoch, vehicle_id, calibration_id) DO NOTHING',
      targetKey(target));
    guard();
    await insert(db, 'fuel_snapshots', {...key, ...rootFields(s)}, guard);
    for (var i = 0; i < s.vehicle.groupIds.length; i++) {
      await insert(db, 'fuel_snapshot_groups', {...key,
        'member_group_id': s.vehicle.groupIds[i], 'position': i}, guard);
    }
    for (final point in s.points.values) {
      await insert(db, 'fuel_snapshot_points', {...key,
        'point_id': point.id, 'active': point.active ? 1 : 0,
        'created_at_us': point.createdAt.microsecondsSinceEpoch,
        ...measurementFields(point.measurement)}, guard);
    }
  }

  static Future<void> switchPointer(FuelCandidateDatabase db,
    FuelSnapshotIdentity next, String? previous, void Function() guard,
  ) async {
    guard();
    if (previous == null) {
      await insert(db, 'active_fuel_snapshots',
        Map<String, Object?>.fromIterables(snapshotColumns, snapshotKey(next)), guard);
    } else {
      await db.customStatement('UPDATE active_fuel_snapshots SET generation_id = ? '
        'WHERE $targetPredicate AND generation_id = ?',
        [next.generationId, ...targetKey(next.target), previous]);
      guard();
    }
    if (await pointer(db, next.target, guard) != next.generationId) invalid();
    guard();
  }

  static FuelObservationInterval interval(Map<String, Object?> row, String prefix) =>
      FuelObservationInterval(from: time(row, '${prefix}_from_us'),
        through: time(row, '${prefix}_through_us'));

  static Future<FuelCandidateSnapshot> reconstruct(FuelCandidateDatabase db,
    FuelSnapshotIdentity identity, void Function() guard,
  ) async {
    guard();
    final target = identity.target;
    if (target.partition.binding != FuelCandidateDatabase.fixtureBinding) invalid();
    final key = snapshotKey(identity);
    final root = (await db.customSelect(
      'SELECT * FROM fuel_snapshots WHERE $snapshotPredicate LIMIT 2',
      variables: key.map(Variable<String>.new).toList()).getSingle()).data;
    guard();
    requireKey(root, snapshotColumns, key);
    if (requiredValue<String>(root, 'coverage') != FuelPointCoverage.unverified.name) invalid();
    final manifest = FuelSnapshotManifest(identity: identity,
      vehicleInterval: interval(root, 'vehicle'), masterInterval: interval(root, 'master'),
      pointsInterval: interval(root, 'points'), pointCount: requiredValue<int>(root, 'point_count'));
    final rawGroups = await db.customSelect(
      'SELECT * FROM fuel_snapshot_groups WHERE $snapshotPredicate ORDER BY position LIMIT 129',
      variables: key.map(Variable<String>.new).toList()).get();
    guard();
    if (rawGroups.isEmpty || rawGroups.length > FuelCandidateLimits.maxGroups) invalid();
    final groups = <String>[];
    for (final group in rawGroups) {
      requireKey(group.data, snapshotColumns, key);
      if (requiredValue<int>(group.data, 'position') != groups.length) invalid();
      groups.add(requiredValue<String>(group.data, 'member_group_id'));
    }
    final vehicle = FuelCandidateVehicle(id: target.vehicleId,
      organizationId: target.partition.workspace.organizationId,
      groupIds: groups, active: flag(root, 'vehicle_active'));
    final master = FuelCandidateMaster(id: target.calibrationId,
      vehicleId: target.vehicleId, nestedVehicleId: target.vehicleId,
      organizationId: target.partition.workspace.organizationId,
      active: flag(root, 'calibration_active'), vehicleActive: flag(root, 'master_vehicle_active'),
      tankCapacityL: number(root, 'tank_capacity_l'), createdAt: time(root, 'created_at_us'),
      plateNumber: optional<String>(root, 'plate_number'),
      vehicleName: optional<String>(root, 'vehicle_name'));
    final countValue = await count(db, 'fuel_snapshot_points', snapshotPredicate, key, guard);
    if (countValue != manifest.pointCount) invalid();
    final points = <FuelCandidatePoint>[];
    var bytes = 128 + vehicle.logicalBytes + master.logicalBytes;
    while (points.length < countValue) {
      guard();
      final remaining = countValue - points.length;
      final size = remaining < 50 ? remaining : 50;
      final rows = await db.customSelect(
        'SELECT * FROM fuel_snapshot_points WHERE $snapshotPredicate ORDER BY point_id LIMIT ? OFFSET ?',
        variables: [...key.map(Variable<String>.new), Variable<int>(size),
          Variable<int>(points.length)]).get();
      guard();
      if (rows.length != size) invalid();
      for (final row in rows) {
        requireKey(row.data, snapshotColumns, key);
        final point = FuelCandidatePoint(id: requiredValue<String>(row.data, 'point_id'),
          calibrationId: target.calibrationId, active: flag(row.data, 'active'),
          createdAt: time(row.data, 'created_at_us'), measurement: measurement(row.data));
        bytes += point.logicalBytes;
        if (bytes > FuelCandidateLimits.maxSnapshotBytes) invalid();
        points.add(point);
      }
    }
    final result = FuelCandidateSnapshot(manifest: manifest, vehicle: vehicle, master: master, points: points);
    guard();
    return result;
  }

  /// Exact typed comparison; order of dedicated points is not meaningful.
  /// Numeric equality is semantic including signed zero, mV tag is exact.
  static void requireEquivalent(FuelCandidateSnapshot staged, FuelCandidateSnapshot read) {
    if (staged.identity != read.identity || staged.logicalBytes != read.logicalBytes ||
        staged.vehicle.groupIds.length != read.vehicle.groupIds.length ||
        staged.points.length != read.points.length) invalid();
    final left = rootFields(staged), right = rootFields(read);
    if (left.entries.any((entry) => !right.containsKey(entry.key) ||
        right[entry.key] != entry.value)) invalid();
    for (var i = 0; i < staged.vehicle.groupIds.length; i++) {
      if (staged.vehicle.groupIds[i] != read.vehicle.groupIds[i]) invalid();
    }
    for (final entry in staged.points.entries) {
      final stored = read.points[entry.key];
      if (stored == null || !entry.value.sameAs(stored)) invalid();
    }
  }
}
