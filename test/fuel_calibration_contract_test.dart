import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/data/fuel_calibration_contract.dart';
import 'package:ottogo_fms_technician/domain/fuel_calibration.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle_download.dart';

void main(){
  final scope=VehicleWorkspace(account:MasterScope(origin:'https://example.invalid',accountId:'a',scopeKey:'s'),
    organizationId:'org');
  Map<String,Object?> point({String id='p',String calibrationId='c',num mv=1200,num liters=12.5,bool active=true})=> {
    'id':id,'calibrationId':calibrationId,'mv':mv,'liters':liters,'active':active,'createdAt':'2026-01-01T00:00:00Z',
  };
  Map<String,Object?> master({String org='org',num capacity=120.5})=>{
    'id':'c','vehicleId':'v','vehicle':{'id':'v','organizationId':org,'active':true},
    'tankCapacityL':capacity,'active':true,'createdAt':'2026-01-01T00:00:00Z','points':[point()],
  };
  FuelCalibrationSnapshot snapshot({num liters=12.5,num capacity=120.5})=>FuelCalibrationSnapshot(workspace:scope,
    calibration:parseFuelDetail({'data':master(capacity:capacity)},'v','c','org'),
    points:parseFuelPoints({'data':[point(liters:liters)]},'c'),fetchedAt:DateTime.utc(2026));
  test('list uses only supported query and actual pagination',(){
    final q=FuelCalibrationQuery(vehicleId:'v');
    expect(q.toQuery(),{'vehicleId':'v','page':1,'limit':50});
    final r=parseFuelPage({'data':[master()],'pagination':{'total':1,'limit':10,'page':1}},q,'org');
    expect(r.limit,10);expect(r.items.single.points.single.liters,12.5);
  });
  test('detail rejects foreign scope and points reject wrong parent or duplicate identity',(){
    expect(()=>parseFuelDetail({'data':master(org:'other')},'v','c','org'),throwsA(isA<FuelFailure>()));
    expect(()=>parseFuelDetail({'data':master()},'v','other','org'),throwsA(isA<FuelFailure>()));
    expect(()=>parseFuelPoints({'data':[point(calibrationId:'other')]},'c'),throwsA(isA<FuelFailure>()));
    expect(()=>parseFuelPoints({'data':[point(),point()]},'c'),throwsA(isA<FuelFailure>()));
    expect(()=>parseFuelPoints({'data':[point(mv:double.nan)]},'c'),throwsA(isA<FuelFailure>()));
  });
  test('bulk request and exact unique acknowledgement without assuming ordering',(){
    final a=FuelPointMeasurement(mv:1250,liters:13),b=FuelPointMeasurement(mv:1400,liters:20);
    final req=CreateFuelPointsRequest([a,b]);
    expect(req.toJson(),{'points':[{'mv':1250,'liters':13.0},{'mv':1400,'liters':20.0}]});
    final result=parseCreatedFuelPoints({'data':[point(id:'p2',mv:1400,liters:20),point(id:'p1',mv:1250,liters:13)]},'c');
    expect(matchesCreatedMeasurements(req,result,{'p'}),true);
    expect(matchesCreatedMeasurements(req,result,{'p1'}),false);
    expect(matchesCreatedMeasurements(req,[result.first],{}),false);
    expect(matchesCreatedMeasurements(CreateFuelPointsRequest([a,a]),result,{}),false);
  });
  test('PUT retains returned value rather than assuming it echoes request',(){
    final request=FuelPointMeasurement(mv:1250,liters:13);
    final response=parseUpdatedFuelPoint({'data':point()},'c','p');
    expect(request.matches(response),false);
    expect(()=>parseUpdatedFuelPoint({'data':point()},'c','other'),throwsA(isA<FuelFailure>()));
  });
  test('draft correction is reversible locally; new point payload separate',(){
    final original=snapshot();
    final draft=FuelCalibrationDraft(original:original)
      .upsert(FuelPointDraft(localId:'edit',existingPointId:'p',measurement:FuelPointMeasurement(mv:1250,liters:13)))
      .upsert(FuelPointDraft(localId:'new',measurement:FuelPointMeasurement(mv:1400,liters:20)));
    expect(draft.additions.length,1);expect(draft.corrections.keys,['p']);
    expect(draft.discardLocal('edit').original.points.single.liters,12.5);
    expect(draft.discardLocal('new').additions,isEmpty);
    expect(reviewFuelDraft(draft,snapshot()),FuelDraftReview.manualReviewRequired);
    expect(reviewFuelDraft(draft,snapshot(liters:14)),FuelDraftReview.changedPoints);
    expect(reviewFuelDraft(draft,snapshot(capacity:130)),FuelDraftReview.changedMaster);
    expect(()=>draft.upsert(FuelPointDraft(localId:'wrong',existingPointId:'missing',
      measurement:FuelPointMeasurement(mv:1,liters:1))),throwsArgumentError);
  });
  test('advisory warnings preserve measurements',(){
    final draft=FuelCalibrationDraft(original:snapshot()).upsert(FuelPointDraft(localId:'new',
      measurement:FuelPointMeasurement(mv:1200,liters:130)));
    expect(fuelDraftWarnings(draft),hasLength(2));
    expect(draft.additions.single.liters,130);
  });
}
