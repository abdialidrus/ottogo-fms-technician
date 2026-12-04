import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:ottogo_fms_technician/data/sqlite_work_repository.dart';
import 'package:ottogo_fms_technician/domain/work_session.dart';
import 'package:ottogo_fms_technician/domain/inventory.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('draft revision, restart, completion and immutable outbox', (_) async {
    final path = p.join(await getDatabasesPath(), 'test-${const Uuid().v4()}.db');
    SqliteWorkRepository? repo;
    try {
      final first = await SqliteWorkRepository.openDemo(databasePath: path);
      repo = first;
      final draft = WorkSession(id: 'work', kind: WorkKind.maintenance,
        unit: 'UNIT-EXAMPLE', device: 'GPS-EXAMPLE', notes: 'Example result',
        createdAt: DateTime.utc(2026), updatedAt: DateTime.utc(2026));
      await first.saveDraft(draft);
      await expectLater(first.saveDraft(draft), throwsA(isA<DraftRevisionConflict>()));
      await first.close();
      repo = null;
      final reopened = await SqliteWorkRepository.openDemo(databasePath: path);
      repo = reopened;
      final recovered = (await reopened.list()).single;
      expect(recovered.revision, 1);
      expect(recovered.notes, draft.notes);
      expect(await reopened.pending(), isEmpty);
      await reopened.complete(recovered);
      final completed = (await reopened.list()).single;
      expect(completed.state, WorkState.completedLocally);
      expect(completed.revision, 2);
      expect((await reopened.pending()).single.sessionId, 'work');
      await expectLater(reopened.complete(recovered), throwsStateError);
      expect(await reopened.pending(), hasLength(1));
    } finally {
      await repo?.close();
      await deleteDatabase(path);
    }
  });

  testWidgets('changed inventory reference blocks completion without losing draft', (_) async {
    final path = p.join(await getDatabasesPath(), 'test-${const Uuid().v4()}.db');
    final repo = await SqliteWorkRepository.openDemo(databasePath: path);
    try {
      final now = DateTime.utc(2026);
      await repo.inventory.save(InventoryEntry(id: 'gps', kind: InventoryKind.device,
        identifier: 'GPS-OLD', site: 'A', label: '', updatedAt: now));
      final draft = WorkSession(id: 'work', kind: WorkKind.maintenance,
        unit: 'UNIT', device: 'GPS-OLD', notes: 'Example result',
        deviceReference: const InventoryReference(id: 'gps', identifier: 'GPS-OLD', site: 'A'),
        createdAt: now, updatedAt: now);
      await repo.saveDraft(draft);
      await repo.inventory.save(InventoryEntry(id: 'gps', kind: InventoryKind.device,
        identifier: 'GPS-NEW', site: 'A', label: '', updatedAt: now));
      await expectLater(repo.complete((await repo.list()).single),
        throwsA(isA<StaleInventoryReference>()));
      expect((await repo.list()).single.state, WorkState.draft);
      expect(await repo.pending(), isEmpty);
    } finally {
      await repo.close();
      await deleteDatabase(path);
    }
  });
}
