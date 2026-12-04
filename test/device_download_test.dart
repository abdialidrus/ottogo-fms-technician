import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/gps_device.dart';
import 'package:ottogo_fms_technician/domain/device_download.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';

GpsDevice sample(String id, {String org='org'}) => GpsDevice(
  summary:VehicleDeviceSummary(id:id,active:true,sensors:[]),
  groups:[DeviceGroup(id:'g',organizationId:org,active:true)]);
class FakeRemote implements DeviceReadRemote {
  final Map<int,List<GpsDevice>> pages = {};
  final List<int> calls = [];
  List<UnassignedDevice> candidates = [];
  Set<String>? knownIds;
  bool failUnassigned = false;
  void Function()? afterPage;
  @override
  Future<DevicePage> devices(DeviceQuery q) async {
    calls.add(q.page.page);
    final result = DevicePage(request:q.page,items:pages[q.page.page] ?? []);
    afterPage?.call();
    return result;
  }
  @override
  Future<GpsDevice> device(String id) async => throw UnimplementedError();
  @override
  Future<List<UnassignedDevice>> unassigned(Set<String> knownScopedIds) async {
    knownIds = knownScopedIds;
    if (failUnassigned) throw StateError('Synthetic network error');
    return candidates;
  }
}
void main() {
  final scope = DeviceScope(account:MasterScope(origin:'https://example.invalid',
    accountId:'a',scopeKey:'s'),organizationId:'org',groupId:'g');
  test('short page does not terminate; empty page yields unverified candidate only', () async {
    final remote = FakeRemote()
      ..pages[1]=[sample('a')]
      ..pages[2]=[sample('b')]
      ..candidates=[const UnassignedDevice(id:'b',active:true)];
    final repo = DeviceInventoryRepository(remote:remote,scope:scope,
      isScopeCurrent:()=>true,clock:()=>DateTime.utc(2026));
    final result = await repo.stage(pageSize:2);
    expect(remote.calls,[1,2,3]);
    expect(remote.knownIds,{'a','b'});
    expect(result.devices.map((d)=>d.id),['a','b']);
    expect(result.unassigned.single.id,'b');
    expect(result.completenessVerified,false);
  });
  test('repeated page, foreign scope, unknown candidate, bounds fail closed', () async {
    final remote = FakeRemote()..pages[1]=[sample('a')]..pages[2]=[sample('a')];
    final repo = DeviceInventoryRepository(remote:remote,scope:scope,
      isScopeCurrent:()=>true,clock:()=>DateTime.utc(2026));
    await expectLater(repo.stage(),throwsA(isA<DeviceFailure>()));
    remote.pages[2]=[sample('b',org:'other')];
    await expectLater(repo.stage(),throwsA(isA<DeviceFailure>()));
    remote.pages.remove(2);
    remote.candidates=[const UnassignedDevice(id:'foreign',active:true)];
    await expectLater(repo.stage(),throwsA(isA<DeviceFailure>()));
    remote.candidates=[];
    await expectLater(repo.stage(maxPages:1),throwsA(isA<DeviceFailure>()));
  });
  test('session changes and failed unassigned query return no candidate', () async {
    var current=true;
    final remote=FakeRemote()..pages[1]=[sample('a')]..failUnassigned=true;
    final repo=DeviceInventoryRepository(remote:remote,scope:scope,
      isScopeCurrent:()=>current,clock:()=>DateTime.utc(2026));
    await expectLater(repo.stage(),throwsStateError);
    remote.failUnassigned=false;
    remote.afterPage=()=>current=false;
    await expectLater(repo.stage(),throwsA(isA<DeviceFailure>()));
    current=true;
    remote.afterPage=null;
    expect((await repo.stage()).devices.single.id,'a');
  });
}
