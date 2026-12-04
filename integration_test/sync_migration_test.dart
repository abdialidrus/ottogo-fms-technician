import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:ottogo_fms_technician/data/sqlite_inventory_repository.dart';
import 'package:ottogo_fms_technician/data/sqlite_work_repository.dart';
import 'package:ottogo_fms_technician/data/sqlite_sync_store.dart';
import 'package:ottogo_fms_technician/domain/sync_operation.dart';
import 'package:ottogo_fms_technician/domain/work_session.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('v2 outbox migration preserves payload and blocks dispatch', (_) async {
    final path = p.join(await getDatabasesPath(), 'sync-test-${const Uuid().v4()}.db');
    final now = DateTime.utc(2026, 12, 4);
    Database? raw;
    SqliteWorkRepository? repo;
    try {
      final legacy = await openDatabase(path, version: 2, onCreate: (db, _) async {
        await db.execute('CREATE TABLE work_sessions (id TEXT PRIMARY KEY NOT NULL, state TEXT NOT NULL, updated_at TEXT NOT NULL, body TEXT NOT NULL)');
        await db.execute('CREATE TABLE sync_outbox (id TEXT PRIMARY KEY NOT NULL, session_id TEXT NOT NULL UNIQUE REFERENCES work_sessions(id), created_at TEXT NOT NULL, payload TEXT NOT NULL)');
        await SqliteInventoryRepository.createSchema(db);
      });
      raw = legacy;
      final session = WorkSession(id: 'work', kind: WorkKind.maintenance, createdAt: now,
        updatedAt: now, state: WorkState.completedLocally, unit: 'UNIT', device: 'GPS', notes: 'Synthetic');
      final body = jsonEncode(session.toJson());
      await legacy.insert('work_sessions', {'id': 'work', 'state': session.state.name,
        'updated_at': now.toIso8601String(), 'body': body});
      await legacy.insert('sync_outbox', {'id': 'work:work', 'session_id': 'work',
        'created_at': now.toIso8601String(), 'payload': body});
      await legacy.close();
      raw = null;
      final migrated = await SqliteWorkRepository.openDemo(databasePath: path);
      repo = migrated;
      expect((await migrated.pending()).single.sync.status, SyncStatus.blocked);
      expect(await migrated.sync.claimNext(token: 'blocked', now: now), isNull);
      await expectLater(migrated.sync.releaseBlocked('work:work'), throwsStateError);
      expect((await migrated.list()).single.notes, 'Synthetic');
      await migrated.close();
      repo = null;
      final db = await openDatabase(path, version: 3);
      raw = db;
      expect((await db.query('sync_outbox')).single['payload'], body);
      // Synthetic test-only dispatch permission; no network or adapter.
      final store = SqliteSyncStore(db, dispatchEnabled: true);
      await store.releaseBlocked('work:work');
      final claim = await store.claimNext(token: 'a', now: now);
      expect(claim!.payload, body);
      expect(await store.claimNext(token: 'b', now: now), isNull);
      await db.close();
      raw = null;
      final recovered = await SqliteWorkRepository.openDemo(databasePath: path);
      repo = recovered;
      final operation = (await recovered.pending()).single;
      expect(operation.sync.status, SyncStatus.unknownOutcome);
      expect(operation.sync.attempts, 1);
      expect(await recovered.sync.claimNext(token: 'c', now: now), isNull);
      expect((await recovered.list()).single.state, WorkState.completedLocally);
    } finally {
      await raw?.close();
      await repo?.close();
      await deleteDatabase(path);
    }
  });
}
