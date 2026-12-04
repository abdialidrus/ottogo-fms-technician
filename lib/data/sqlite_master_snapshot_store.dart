import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../domain/master_data.dart';
import 'master_data_contract.dart';

/// Synthetic/test-only storage adapter. This database is not encrypted.
/// Do not connect to real API accounts or operational data. No registration
/// in either production or authentication preview.
class SqliteMasterSnapshotStore implements MasterSnapshotStore {
  SqliteMasterSnapshotStore.forSyntheticData(this._db);
  final Database _db;

  static Future<void> createSchema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE synthetic_master_snapshots (
        origin TEXT NOT NULL,
        account_id TEXT NOT NULL,
        scope_key TEXT NOT NULL,
        downloaded_at TEXT NOT NULL,
        payload TEXT NOT NULL,
        PRIMARY KEY (origin, account_id, scope_key)
      )
    ''');
  }

  @override
  Future<MasterSnapshot?> read(MasterScope scope) async {
    final rows = await _db.query('synthetic_master_snapshots',
      where: 'origin = ? AND account_id = ? AND scope_key = ?',
      whereArgs: [scope.origin, scope.accountId, scope.scopeKey], limit: 1);
    if (rows.isEmpty) return null;
    final row = rows.single;
    try {
      final json = jsonDecode(row['payload'] as String) as Map<String, dynamic>;
      return MasterSnapshot(scope: scope, downloadedAt: DateTime.parse(row['downloaded_at'] as String),
        organizations: (json['organizations'] as List).map(parseOrganization),
        vehicleModels: (json['vehicleModels'] as List).map(parseVehicleModel),
        vehicleTypes: (json['vehicleTypes'] as List).map(parseVehicleType),
        dataSources: (json['dataSources'] as List).map(parseDataSource));
    } catch (_) {
      throw const MasterFailure(MasterFailureKind.storage);
    }
  }

  @override
  Future<void> replace(MasterSnapshot snapshot) async {
    final scope = snapshot.scope;
    final payload = jsonEncode({
      'organizations': snapshot.organizations.map(encodeOrganization).toList(),
      'vehicleModels': snapshot.vehicleModels.map(encodeVehicleModel).toList(),
      'vehicleTypes': snapshot.vehicleTypes.map(encodeVehicleType).toList(),
      'dataSources': snapshot.dataSources.map(encodeDataSource).toList(),
    });
    await _db.transaction((tx) async {
      await tx.insert('synthetic_master_snapshots', {
        'origin': scope.origin, 'account_id': scope.accountId, 'scope_key': scope.scopeKey,
        'downloaded_at': snapshot.downloadedAt.toUtc().toIso8601String(), 'payload': payload,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }
}
