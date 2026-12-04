import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/master_data.dart';
import 'package:ottogo_fms_technician/domain/vehicle.dart';
import 'package:ottogo_fms_technician/data/vehicle_contract.dart';
import 'package:ottogo_fms_technician/data/master_data_contract.dart';

Map<String, Object?> vehicleJson({String id = 'v', String org = 'org'}) => {
  'id': id, 'organizationId': org, 'active': true,
  'plateNumber': 'DEMO 01', 'name': 'Synthetic vehicle', 'groups': [
    {'id': 'group', 'organizationId': org}
  ], 'hourMeter': 1250.5, 'currentOdometerKm': 15450.2,
  'createdAt': '2026-12-04T00:00:00Z', 'created_at': '2026-12-04T07:00:00+07:00',
  'device': {'id': 'gps', 'active': true, 'sensors': [
    {'key': 'dallasTemperature1', 'enabled': true, 'slot': 1}
  ], 'config': {'fuelAnalogInput': 1, 'dallasTemperature1Enabled': true}},
  'odometerSync': {'status': 'queued', 'requestId': 'synthetic-request'},
};

void main() {
  test('vehicle root and paginated list share parser; preserve decimal and absent values', () {
    final json = vehicleJson();
    final v = parseVehicle(json);
    final page = parseMasterPage({'data': [json], 'pagination': {'total': 1, 'page': 1, 'limit': 20}},
      PageRequest(page: 1, limit: 20), parseVehicle, nested: true);
    expect(page.items.single.id, v.id);
    expect(v.meter.hourMeter, 1250.5);
    expect(v.meter.hourMeterBase, isNull);
    expect(v.device!.config!.temperatureSlots.first.enabled, true);
    expect(v.device!.config!.temperatureSlots[1].enabled, isNull);
    expect(v.odometerSync!.status, 'queued');
    expect(parseVehicle({...json, 'device': null}).device, isNull);
  });
  test('inconsistent organization and timestamp aliases fail closed', () {
    expect(() => parseVehicle({...vehicleJson(), 'organization': {
      'id': 'other', 'name': 'Other', 'code': 'OTHER', 'active': true}}),
      throwsA(isA<VehicleFailure>()));
    expect(() => parseVehicle({...vehicleJson(), 'created_at': '2026-12-05T00:00:00Z'}),
      throwsA(isA<VehicleFailure>()));
  });
  test('meter response uses vehicleId and does not invent absent base fields', () {
    final result = parseVehicleMeter({'vehicleId': 'v', 'hourMeter': 0, 'currentOdometerKm': 1.5}, 'v');
    expect(result.hourMeter, 0);
    expect(result.deviceDistanceBaseKm, isNull);
    expect(() => parseVehicleMeter({'vehicleId': 'other'}, 'v'), throwsA(isA<VehicleFailure>()));
    expect(() => parseVehicleMeter({'vehicleId': 'v', 'hourMeter': 'bad'}, 'v'), throwsA(isA<VehicleFailure>()));
  });
  test('calibration payloads are distinct and contain no invented historical timestamp', () {
    expect(CalibrationRequest(MeterKind.hourMeter, 1250.5).toJson(), {'hourMeter': 1250.5});
    expect(CalibrationRequest(MeterKind.odometer, 15450.2).toJson(), {'odometerKm': 15450.2});
    expect(() => CalibrationRequest(MeterKind.hourMeter, -1), throwsArgumentError);
    expect(() => CalibrationRequest(MeterKind.odometer, double.nan), throwsArgumentError);
    final result = parseCalibrationResult({'vehicleId': 'v', 'odometerKm': 15450.2,
      'calibratedAt': '2026-12-04T00:00:00Z', 'odometerAnchorAt': '2026-12-04T00:00:00Z'}, 'v', MeterKind.odometer);
    expect(result.value, 15450.2);
    expect(result.odometerAnchorAt, DateTime.utc(2026,12,4));
    expect(() => parseCalibrationResult({'vehicleId': 'v', 'odometerKm': 1,
      'calibratedAt': '2026-12-04T00:00:00Z'}, 'v', MeterKind.hourMeter), throwsA(isA<VehicleFailure>()));
  });
  test('adjustment history is not a paginated contract; preserve incomplete marker', () {
    final body = {'data': [{'id': 'log', 'oldHourMeter': 1, 'newHourMeter': 2}], 'total': 2};
    final result = parseAdjustmentHistory(body, 'v');
    expect(result.isComplete, false);
    expect(result.items.single.newHourMeter, 2);
    expect(() => parseAdjustmentHistory({...body, 'total': 0}, 'v'), throwsA(isA<VehicleFailure>()));
    expect(parseAdjustmentHistory({'data': [], 'total': 0}, 'v').isComplete, true);
  });
  test('query and normalized local matches keep explicit scope and ambiguity', () {
    final query = VehicleQuery(page: PageRequest(page: 1, limit: 20, sortBy: 'updated_at'),
      organizationId: 'org', groupId: 'group');
    expect(query.toQuery(), {'page':1,'limit':20,'sort_by':'updated_at','sort_dir':'desc',
      'organizationId':'org','groupId':'group'});
    final result = localPlateMatches([parseVehicle(vehicleJson()), parseVehicle(vehicleJson(id:'v2')),
      parseVehicle(vehicleJson(id:'v3',org:'other'))], 'org', ' demo 01 ');
    expect(result.map((v) => v.id), ['v','v2']);
  });
}
