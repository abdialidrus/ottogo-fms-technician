import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../domain/work_repository.dart';
import '../domain/work_session.dart';
import 'sqlite_inventory_repository.dart';
import '../domain/inventory.dart';
import 'sqlite_sync_store.dart';
import '../features/fuel_calibration/data/sqlite_demo_fuel_draft_store.dart';
import '../features/work_sessions/domain/demo_work_repository.dart';

/// Isolated synthetic-data workspace. Never open this database for a real account.
/// Real deployment requires encrypted, account/site-scoped storage and auth.
class SqliteWorkRepository implements WorkRepository {
  SqliteWorkRepository(this._db);
  final Database _db;
  SqliteInventoryRepository get inventory => SqliteInventoryRepository(_db);
  SqliteSyncStore get sync => SqliteSyncStore(_db);
  SqliteDemoFuelDraftStore get demoFuelDrafts => SqliteDemoFuelDraftStore(_db);

  Future<void> close() => _db.close();

  static Future<SqliteWorkRepository> openDemo({String? databasePath}) async {
    final db = await openDatabase(
      databasePath ?? p.join(await getDatabasesPath(), 'fms_technician_demo_v1.db'),
      version: 4,
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await SqliteInventoryRepository.createSchema(db);
        if (oldVersion < 3) await SqliteSyncStore.addColumns(db);
        if (oldVersion < 4) await SqliteDemoFuelDraftStore.createSchema(db);
      },
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE work_sessions (
            id TEXT PRIMARY KEY NOT NULL,
            state TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            body TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE sync_outbox (
            id TEXT PRIMARY KEY NOT NULL,
            session_id TEXT NOT NULL UNIQUE REFERENCES work_sessions(id),
            created_at TEXT NOT NULL,
            payload TEXT NOT NULL
          )
        ''');
        await db.execute('CREATE INDEX work_updated_idx ON work_sessions(updated_at)');
        await SqliteInventoryRepository.createSchema(db);
        await SqliteSyncStore.addColumns(db);
        await SqliteDemoFuelDraftStore.createSchema(db);
      },
    );
    final repository = SqliteWorkRepository(db);
    try {
      await repository.sync.recoverInterrupted();
      return repository;
    } on Object {
      // Startup owns this handle until successful return. Preserve the
      // original failure, never delete/recreate the database on recovery.
      try {
        await repository.close();
      } on Object {
        // No raw database diagnostics escape the startup boundary.
      }
      rethrow;
    }
  }

  @override
  Future<List<WorkSession>> list() => _listFrom(_db);

  static Future<List<WorkSession>> _listFrom(DatabaseExecutor executor) async {
    final rows = await executor.query('work_sessions', orderBy: 'updated_at DESC');
    return rows.map((r) => WorkSession.fromJson(
      Map<String, dynamic>.from(jsonDecode(r['body'] as String) as Map),
    )).toList(growable: false);
  }

  /// Consistent local snapshot for activity and Sync Center. Fuel proposals
  /// are a separate summary, never enqueued or merged into sync statuses.
  Future<DemoWorkSnapshot> readDemoSnapshot() =>
      _db.transaction((tx) async => DemoWorkSnapshot(
        sessions: await _listFrom(tx),
        pending: await SqliteSyncStore.listFrom(tx),
        fuelDrafts: await SqliteDemoFuelDraftStore.summarize(tx),
      ));

  Future<void> _write(Transaction tx, WorkSession session) async {
    final previous = await tx.query('work_sessions', columns: ['state', 'body'],
      where: 'id = ?', whereArgs: [session.id], limit: 1);
    if (previous.isNotEmpty && previous.first['state'] != WorkState.draft.name) {
      throw StateError('Completed local records are immutable.');
    }
    final storedRevision = previous.isEmpty ? 0 : WorkSession.fromJson(
      Map<String, dynamic>.from(jsonDecode(previous.first['body'] as String) as Map),
    ).revision;
    if (storedRevision != session.revision) throw const DraftRevisionConflict();
    final persisted = session.withRevision(storedRevision + 1);
    final row = <String, Object?>{
      'id': session.id, 'state': session.state.name,
      'updated_at': session.updatedAt.toUtc().toIso8601String(),
      'body': jsonEncode(persisted.toJson()),
    };
    if (previous.isEmpty) {
      await tx.insert('work_sessions', row);
    } else {
      await tx.update('work_sessions', row, where: 'id = ?', whereArgs: [session.id]);
    }
  }

  @override
  Future<void> saveDraft(WorkSession session) async {
    if (session.state != WorkState.draft) throw StateError('Expected draft.');
    await _db.transaction((tx) => _write(tx, session));
  }

  Future<void> _validateReference(Transaction tx, InventoryReference? reference, InventoryKind kind) async {
    if (reference == null) return;
    final rows = await tx.query('demo_inventory', columns: ['kind', 'identifier', 'site'],
      where: 'id = ?', whereArgs: [reference.id], limit: 1);
    if (rows.isEmpty || rows.single['kind'] != kind.name ||
        rows.single['identifier'] != reference.identifier || rows.single['site'] != reference.site) {
      throw const StaleInventoryReference();
    }
  }

  @override
  Future<void> complete(WorkSession session) async {
    if (session.state != WorkState.draft || validateCompletion(session).isNotEmpty) {
      throw ArgumentError('Invalid local completion.');
    }
    final completed = session.complete(DateTime.now().toUtc());
    await _db.transaction((tx) async {
      await _validateReference(tx, completed.vehicleReference, InventoryKind.vehicle);
      await _validateReference(tx, completed.deviceReference, InventoryKind.device);
      await _write(tx, completed);
      await tx.insert('sync_outbox', {
        'id': 'work:${completed.id}',
        'session_id': completed.id,
        'created_at': completed.updatedAt.toIso8601String(),
        'payload': jsonEncode(completed.withRevision(completed.revision + 1).toJson()),
      });
    });
  }

  @override
  Future<List<PendingOperation>> pending() => sync.list();
}
