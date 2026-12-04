import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';

Vehicle sample(String id, {String org = 'org'}) => Vehicle(id: id, organizationId: org,
  active: true, groupIds: ['g'], meter: VehicleMeter(vehicleId:id), plateNumber: 'DEMO');
class FakeStore implements VehicleSnapshotStore {
  VehicleSnapshot? current;
  int writes = 0;
  @override
  Future<VehicleSnapshot?> read(VehicleWorkspace workspace) async => current;
  @override
  Future<void> replace(VehicleSnapshot snapshot) async { current = snapshot; writes++; }
}
class FakeRemote implements VehicleReadRemote {
  bool fail = false, wrongScope = false;
  void Function()? afterPage;
  @override
  Future<MasterPage<Vehicle>> vehicles(VehicleQuery query) async {
    if (fail) throw StateError('Synthetic network error');
    final v = sample('v',org: wrongScope ? 'other' : 'org');
    afterPage?.call();
    return MasterPage(items:[v], total:1,page:query.page.page,limit:query.page.limit,metadataFromServer:true);
  }
  @override
  Future<Vehicle> vehicle(String id) async => throw UnimplementedError();
  @override
  Future<Vehicle> byPlate(String plateNumber) async => throw UnimplementedError();
  @override
  Future<VehicleMeter> meter(String id) async => throw UnimplementedError();
  @override
  Future<AdjustmentHistory> adjustmentLogs(String id) async => throw UnimplementedError();
}
void main() {
  test('download failure or scope mismatch preserves previous snapshot', () async {
    final store = FakeStore(), remote = FakeRemote();
    var current = true;
    final scope = VehicleWorkspace(account: MasterScope(origin:'https://example.invalid',accountId:'a',scopeKey:'scope'),
      organizationId:'org', groupId:'g');
    final repo = VehicleInventoryRepository(remote:remote,store:store,workspace:scope,
      isScopeCurrent:() => current, clock:() => DateTime.utc(2026));
    final previous = await repo.refresh();
    expect((await repo.findLocal('demo')).single.id,'v');
    remote.fail = true;
    await expectLater(repo.refresh(),throwsStateError);
    expect(store.current,same(previous));
    remote.fail = false;
    remote.wrongScope = true;
    await expectLater(repo.refresh(),throwsA(isA<VehicleFailure>()));
    expect(store.writes,1);
    remote.wrongScope = false;
    remote.afterPage = () => current = false;
    await expectLater(repo.refresh(),throwsA(isA<VehicleFailure>()));
    expect(store.current,same(previous));
    expect(store.writes,1);
    await expectLater(repo.readLocal(),throwsA(isA<VehicleFailure>()));
  });
}
