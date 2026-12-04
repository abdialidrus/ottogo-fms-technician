import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/data/sqlite_master_snapshot_store.dart';

MasterSnapshot sample(MasterScope scope, String id) => MasterSnapshot(scope: scope,
  downloadedAt: DateTime.utc(2026, 12, 4), organizations: [
    Organization(id: id, name: 'Synthetic', code: 'EX', active: true),
  ], vehicleModels: [], vehicleTypes: [], dataSources: []);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('partitioned snapshot survives reopen and replaces only its own partition', (_) async {
    final path = p.join(await getDatabasesPath(), 'synthetic-master-${const Uuid().v4()}.db');
    Database? db;
    final a = MasterScope(origin: 'https://example.invalid', accountId: 'a', scopeKey: 'site');
    final b = MasterScope(origin: 'https://example.invalid', accountId: 'b', scopeKey: 'site');
    final otherSite = MasterScope(origin: a.origin, accountId: a.accountId, scopeKey: 'other');
    final otherOrigin = MasterScope(origin: 'https://other.invalid', accountId: a.accountId, scopeKey: a.scopeKey);
    try {
      final first = await openDatabase(path, version: 1,
        onCreate: (db, _) => SqliteMasterSnapshotStore.createSchema(db));
      db = first;
      final store = SqliteMasterSnapshotStore.forSyntheticData(first);
      await store.replace(sample(a, 'a1'));
      await store.replace(sample(b, 'b1'));
      await store.replace(sample(a, 'a2'));
      await first.close();
      db = null;
      final second = await openDatabase(path, version: 1);
      db = second;
      final recovered = SqliteMasterSnapshotStore.forSyntheticData(second);
      expect((await recovered.read(a))!.organizations.single.id, 'a2');
      expect((await recovered.read(b))!.organizations.single.id, 'b1');
      expect(await recovered.read(otherSite), isNull);
      expect(await recovered.read(otherOrigin), isNull);
      expect((await recovered.read(a))!.downloadedAt, DateTime.utc(2026, 12, 4));
    } finally {
      await db?.close();
      await deleteDatabase(path);
    }
  });
}
