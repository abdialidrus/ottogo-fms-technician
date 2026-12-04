import 'package:sqflite/sqflite.dart';
import '../domain/inventory.dart';

/// Synthetic inventory only. Never treated as authoritative server inventory.
class SqliteInventoryRepository implements InventoryRepository {
  SqliteInventoryRepository(this._db);
  final Database _db;

  static Future<void> createSchema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE demo_inventory (
        id TEXT NOT NULL PRIMARY KEY,
        kind TEXT NOT NULL,
        identifier TEXT NOT NULL,
        identifier_key TEXT NOT NULL,
        site TEXT NOT NULL,
        site_key TEXT NOT NULL,
        label TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE(kind, site_key, identifier_key)
      )
    ''');
  }

  @override
  Future<List<InventoryEntry>> list() async {
    final rows = await _db.query('demo_inventory', orderBy: 'identifier_key ASC');
    return rows.map((row) => InventoryEntry(
      id: row['id'] as String, kind: InventoryKind.values.byName(row['kind'] as String),
      identifier: row['identifier'] as String, site: row['site'] as String,
      label: row['label'] as String, updatedAt: DateTime.parse(row['updated_at'] as String),
    )).toList(growable: false);
  }

  @override
  Future<void> save(InventoryEntry entry) async {
    if (entry.identifier.trim().isEmpty || entry.site.trim().isEmpty) {
      throw ArgumentError('Identifier and synthetic site required.');
    }
    await _db.transaction((tx) async {
      final duplicate = await tx.query('demo_inventory', columns: ['id'],
        where: 'kind = ? AND site_key = ? AND identifier_key = ? AND id != ?',
        whereArgs: [entry.kind.name, entry.normalizedSite, entry.normalizedIdentifier, entry.id]);
      if (duplicate.isNotEmpty) throw const DuplicateInventoryIdentifier();
      final row = <String, Object?>{
        'id': entry.id, 'kind': entry.kind.name, 'identifier': entry.identifier.trim(),
        'identifier_key': entry.normalizedIdentifier, 'site': entry.site.trim(),
        'site_key': entry.normalizedSite, 'label': entry.label.trim(),
        'updated_at': entry.updatedAt.toUtc().toIso8601String(),
      };
      final count = await tx.update('demo_inventory', row, where: 'id = ?', whereArgs: [entry.id]);
      if (count == 0) await tx.insert('demo_inventory', row);
    });
  }
}
