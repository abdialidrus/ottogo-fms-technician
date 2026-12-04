import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/master_download.dart';

Organization org(String id) => Organization(id: id, name: 'Example', code: id, active: true);
MasterPage<T> page<T extends MasterRecord>(PageRequest q, List<T> items, int total, {int? limit}) =>
  MasterPage(items: items, total: total, page: q.page, limit: limit ?? q.limit, metadataFromServer: true);

class MemoryStore implements MasterSnapshotStore {
  MasterSnapshot? value;
  int writes = 0;
  @override
  Future<MasterSnapshot?> read(MasterScope scope) async => value?.scope.matches(scope) == true ? value : null;
  @override
  Future<void> replace(MasterSnapshot snapshot) async { writes++; value = snapshot; }
}
class FakeRemote implements MasterDataRemote {
  bool failSources = false;
  void Function()? afterModels;
  @override
  Future<MasterPage<Organization>> organizations(PageRequest q) async => page(q, [org('org')], 1);
  @override
  Future<Organization> organization(String id) async => org(id);
  @override
  Future<MasterPage<VehicleModel>> vehicleModels(PageRequest q) async {
    afterModels?.call();
    return page<VehicleModel>(q, [], 0);
  }
  @override
  Future<MasterPage<VehicleType>> vehicleTypes(PageRequest q) async => page<VehicleType>(q, [], 0);
  @override
  Future<MasterPage<DataSource>> dataSources(PageRequest q) async {
    if (failSources) throw StateError('Synthetic download failure');
    return page<DataSource>(q, [], 0);
  }
  @override
  Future<DataSource> dataSource(String id) async => DataSource(id: id, name: 'Example', code: 'EX', type: 'example');
}

void main() {
  test('server effective page size used for subsequent requests', () async {
    final limits = <int>[];
    final result = await downloadMasterPages<Organization>((q) async {
      limits.add(q.limit);
      return page(q, q.page == 1 ? [org('a'), org('b')] : [org('c')], 3, limit: 2);
    }, pageSize: 50);
    expect(limits, [50, 2]);
    expect(result.map((v) => v.id), ['a', 'b', 'c']);
  });
  test('duplicate, changing total and short non-final page fail', () async {
    await expectLater(downloadMasterPages<Organization>((q) async =>
      page(q, [org('a')], 2), pageSize: 1), throwsA(isA<MasterFailure>()));
    await expectLater(downloadMasterPages<Organization>((q) async =>
      page(q, [org('a')], q.page == 1 ? 2 : 3), pageSize: 1), throwsA(isA<MasterFailure>()));
    await expectLater(downloadMasterPages<Organization>((q) async =>
      page(q, [org('a')], 3), pageSize: 2), throwsA(isA<MasterFailure>()));
  });
  test('zero total empty list is valid and page budget is bounded', () async {
    expect(await downloadMasterPages<Organization>((q) async => page<Organization>(q, [], 0),
      pageSize: 10), isEmpty);
    await expectLater(downloadMasterPages<Organization>((q) async => page(q, [org(q.page.toString())], 3),
      pageSize: 1, maxPages: 2), throwsA(isA<MasterFailure>()));
  });
  test('failed final dataset keeps previous snapshot; scope change prevents publish', () async {
    final store = MemoryStore(), remote = FakeRemote();
    var current = true;
    final repository = MasterDataRepository(remote: remote, store: store,
      scope: MasterScope(origin: 'https://example.invalid', accountId: 'a', scopeKey: 'site'),
      isScopeCurrent: () => current, clock: () => DateTime.utc(2026));
    final previous = await repository.refresh();
    remote.failSources = true;
    await expectLater(repository.refresh(), throwsStateError);
    expect(store.writes, 1);
    expect(store.value, same(previous));
    remote.failSources = false;
    remote.afterModels = () => current = false;
    await expectLater(repository.refresh(), throwsA(isA<MasterFailure>()));
    expect(store.writes, 1);
    await expectLater(repository.readLocal(), throwsA(isA<MasterFailure>()));
  });
}
