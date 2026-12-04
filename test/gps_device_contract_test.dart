import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/data/gps_device_contract.dart';
import 'package:ottogo_fms_technician/domain/gps_device.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';

Map<String, Object?> gpsJson({String id = 'gps', String org = 'org',
    String group = 'g', bool groupActive = true}) => {
  'id': id, 'active': true, 'externalId': '000123',
  'simNumber': '0012345', 'dataSourceId': 'source', 'model': 'Example',
  'groups': [{'id': group, 'organizationId': org, 'active': groupActive}],
  'sensors': [{'key': 'dallasTemperature1', 'slot': 1, 'enabled': true}],
  'config': {'fuelAnalogInput': 1, 'dallasTemperature1Enabled': true},
  'createdAt': '2026-12-04T00:00:00Z', 'created_at': '2026-12-04T07:00:00+07:00',
};
void main() {
  final scope = DeviceScope(account: MasterScope(origin:'https://example.invalid',
    accountId:'a',scopeKey:'scope'), organizationId:'org',groupId:'g');
  final query = DeviceQuery(page:PageRequest(page:1,limit:10),groupId:'g');
  test('data-only list and root detail preserve identifiers and shared configuration', () {
    final json = gpsJson();
    final result = parseDevicePage({'data':[json]},query);
    expect(result.items.single.id,'gps');
    expect(result.items.single.externalId,'000123');
    expect(result.items.single.simNumber,'0012345');
    expect(result.items.single.summary.config!.temperatureSlots.first.enabled,true);
    expect(result.items.single.summary.config!.temperatureSlots[1].enabled,isNull);
    expect(parseGpsDeviceDetail(json,'gps').createdAt,DateTime.utc(2026,12,4));
    expect(() => parseGpsDeviceDetail(json,'other'),throwsA(isA<DeviceFailure>()));
  });
  test('scope requires matching active group and organization', () {
    expect(scope.includes(parseGpsDevice(gpsJson())),true);
    expect(scope.includes(parseGpsDevice(gpsJson(org:'other'))),false);
    expect(scope.includes(parseGpsDevice(gpsJson(groupActive:false))),false);
    expect(scope.includes(parseGpsDevice({...gpsJson(),'groups':[]})),false);
    expect(() => parseGpsDevice({...gpsJson(),'groups':null}),throwsA(isA<DeviceFailure>()));
  });
  test('reject invalid aliases, numeric SIM and duplicate IDs', () {
    expect(() => parseGpsDevice({...gpsJson(),'simNumber':123}),throwsA(isA<DeviceFailure>()));
    expect(() => parseGpsDevice({...gpsJson(),'created_at':'2026-12-05T00:00:00Z'}),
      throwsA(isA<DeviceFailure>()));
    expect(() => parseDevicePage({'data':[gpsJson(),gpsJson()]},query),throwsA(isA<DeviceFailure>()));
    expect(() => parseDevicePage({'success':false,'data':[]},query),throwsA(isA<DeviceFailure>()));
  });
  test('unassigned response is a separate summary, not an authorized full device', () {
    final body = {'data':[{'id':'gps','active':true,'externalId':'000123',
      'metaData':{'synthetic':'ignored'}}]};
    final result = parseUnassignedDevices(body);
    expect(result.single.id,'gps');
    expect(result.single.simNumber,isNull);
    expect(() => parseGpsDevice((body['data'] as List).single),throwsA(isA<DeviceFailure>()));
    expect(() => parseUnassignedDevices({'data':[{'id':'a','active':true},{'id':'a','active':true}]}),
      throwsA(isA<DeviceFailure>()));
  });
  test('documented query only; no invented organization or active filter', () {
    expect(query.toQuery(),{'page':1,'limit':10,'sort_by':'created_at','sort_dir':'desc','groupId':'g'});
    expect(() => DeviceQuery(page:PageRequest(page:1,limit:10,active:true),groupId:'g').toQuery(),
      throwsArgumentError);
  });
  test('exact external ID matching preserves ambiguity and leading zeros', () {
    final records = [parseGpsDevice(gpsJson()),parseGpsDevice(gpsJson(id:'gps2'))];
    expect(externalIdMatches(records,' 000123 ').length,2);
    expect(externalIdMatches(records,'123'),isEmpty);
  });
  test('assignment evidence never infers assigned from missing unassigned entry', () {
    expect(assignmentEvidence('a',assignedIds:{},unassignedIds:{}),DeviceAssignmentEvidence.unknown);
    expect(assignmentEvidence('a',assignedIds:{'a'},unassignedIds:{}),DeviceAssignmentEvidence.observedAssigned);
    expect(assignmentEvidence('a',assignedIds:{},unassignedIds:{'a'}),DeviceAssignmentEvidence.observedUnassigned);
    expect(assignmentEvidence('a',assignedIds:{'a'},unassignedIds:{'a'}),DeviceAssignmentEvidence.conflict);
  });
}
