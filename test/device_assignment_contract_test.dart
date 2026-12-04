import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/data/device_assignment_contract.dart';
import 'package:ottogo_fms_technician/domain/device_assignment.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';

void main() {
  final workspace=VehicleWorkspace(account:MasterScope(origin:'https://example.invalid',
    accountId:'account',scopeKey:'scope'),organizationId:'encoded-org');
  final identity=HistoryIdentity(workspace:workspace,encodedVehicleId:'encoded-vehicle',
    numericVehicleId:10,numericOrganizationId:20);
  final now=DateTime.utc(2026,12,4);
  Map<String,Object?> row({int id=1,int vehicle=10,int org=20}) => {
    'ID':id,'VehicleID':vehicle,'DeviceID':30,'OrganizationID':org,
    'Active':true,'DeviceActive':false,'AssignedAt':'2026-01-01T07:00:00.123456+07:00',
    'UnassignedAt':null,'DeviceExternalID':'000123','DeviceSimNumber':'000456',
    'DeviceModel':'Synthetic GPS','IsPlugAndPlay':false,
  };
  Map<String,Object?> sync({String device='encoded-gps'}) => {
    'status':'queued','vehicleId':'encoded-vehicle','deviceId':device,'requestId':'synthetic-request',
  };
  test('PascalCase numeric namespace and offset timestamps; independent active flags', () {
    final history=parseDeviceAssignmentHistory({'message':'success','data':[row()]},identity,now);
    final record=history.records.single;
    expect(record.vehicleId,10);
    expect(record.deviceId,30);
    expect(record.assignedAt,DateTime.utc(2026,1,1,0,0,0,123,456));
    expect(record.unassignedAt,isNull);
    expect(record.active,true);
    expect(record.deviceActive,false);
    expect(record.deviceSimNumber,'000456');
    expect(history.completenessVerified,false);
  });
  test('wrong numeric scope, duplicates, placeholder and string ID rejected', () {
    for(final bad in [
      [row(vehicle:11)], [row(org:21)], [row(),row()],
      [<String,Object?>{}], [{...row(),'DeviceID':'30'}],
      [{...row(),'AssignedAt':'2026-01-01T07:00:00'}],
    ]) {
      expect(()=>parseDeviceAssignmentHistory({'data':bad},identity,now),throwsA(isA<AssignmentFailure>()));
    }
  });
  test('historical detach and inconsistent period are preserved', () {
    final history=parseDeviceAssignmentHistory({'data':[
      {...row(),'Active':false,'UnassignedAt':'2026-02-01T00:00:00Z'},
      {...row(id:2),'Active':false},
    ]},identity,now);
    expect(history.records.firstWhere((r)=>r.id==1).inconsistentPeriod,false);
    expect(history.records.firstWhere((r)=>r.id==2).inconsistentPeriod,true);
  });
  test('attach payload and acknowledgement do not imply device execution', () {
    expect(AttachDeviceRequest('encoded-gps').toJson(),{'deviceId':'encoded-gps'});
    final result=parseAttachResult({'vehicleId':'encoded-vehicle','deviceId':'encoded-gps',
      'odometerSync':sync()},'encoded-vehicle','encoded-gps');
    expect(result.odometerSync!.status,'queued');
    expect(()=>parseAttachResult({'vehicleId':'encoded-vehicle','deviceId':'encoded-gps',
      'odometerSync':sync(device:'other')},'encoded-vehicle','encoded-gps'),throwsA(isA<AssignmentFailure>()));
  });
  test('detach and sync verify expected targets, reject nonfinite readings', () {
    expect(()=>parseDetachResult({'vehicleId':'encoded-vehicle','deviceId':'other'},
      'encoded-vehicle','encoded-gps'),throwsA(isA<AssignmentFailure>()));
    final body={'vehicleId':'encoded-vehicle','odometerKm':123.5,'odometerSync':sync()};
    expect(parseOdometerDispatchResult(body,'encoded-vehicle','encoded-gps').odometerKm,123.5);
    expect(()=>parseOdometerDispatchResult({...body,'odometerKm':double.nan},
      'encoded-vehicle','encoded-gps'),throwsA(isA<AssignmentFailure>()));
  });
  test('stale detach intent blocked, matching target still requires review', () {
    final intent=AssignmentIntent(workspace:workspace,vehicleId:'encoded-vehicle',
      kind:AssignmentKind.detach,recordedAt:now,expectedDeviceId:'old');
    Vehicle vehicle(String device)=>Vehicle(id:'encoded-vehicle',organizationId:'encoded-org',
      active:true,groupIds:[],meter:const VehicleMeter(vehicleId:'encoded-vehicle'),
      device:VehicleDeviceSummary(id:device,active:true,sensors:[]));
    expect(reviewAssignment(intent,vehicle('new')),AssignmentReview.changedAssignment);
    expect(reviewAssignment(intent,vehicle('old')),AssignmentReview.reviewRequired);
    expect(()=>AssignmentIntent(workspace:workspace,vehicleId:'encoded-vehicle',
      kind:AssignmentKind.detach,recordedAt:now),throwsArgumentError);
  });
}
