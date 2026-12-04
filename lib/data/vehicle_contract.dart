import '../domain/vehicle.dart';
import 'master_data_contract.dart';

Never _invalid() => throw const VehicleFailure(VehicleFailureKind.invalidResponse);
Map<String, dynamic> _obj(Object? v) => v is Map<String, dynamic> ? v : _invalid();
Map<String, dynamic> _body(Object? v) {
  final j = _obj(v);
  if (j['success'] == false) _invalid();
  return j;
}
String? _str(Map<String, dynamic> j, String k) {
  final v = j[k];
  return v == null ? null : v is String ? v : _invalid();
}
String _required(Map<String, dynamic> j, String k) {
  final v = _str(j,k);
  return v != null && v.trim().isNotEmpty ? v : _invalid();
}
bool? _bool(Map<String, dynamic> j, String k) {
  final v = j[k];
  return v == null ? null : v is bool ? v : _invalid();
}
double? _num(Map<String, dynamic> j, String k) {
  final v = j[k];
  return v == null ? null : v is num && v.isFinite ? v.toDouble() : _invalid();
}
int? _int(Map<String, dynamic> j, String k) {
  final v = j[k];
  return v == null ? null : v is int ? v : _invalid();
}
DateTime? _date(Map<String, dynamic> j, String k) {
  final v = _str(j,k);
  return v == null ? null : DateTime.tryParse(v)?.toUtc() ?? _invalid();
}
DateTime? _aliasDate(Map<String, dynamic> j, String a, String b) {
  final first = _date(j,a), second = _date(j,b);
  if (first != null && second != null && first != second) _invalid();
  return first ?? second;
}
List<dynamic> _list(Map<String, dynamic> j, String k) {
  final v = j[k];
  return v is List ? v : _invalid();
}
T? _nested<T>(Map<String, dynamic> j, String k, T Function(Object?) parse) =>
  j[k] == null ? null : parse(j[k]);

VehicleMeter _meter(Map<String, dynamic> j, String id) => VehicleMeter(
  vehicleId: id, plateNumber: _str(j,'plateNumber'), name: _str(j,'name'),
  hourMeter: _num(j,'hourMeter'), hourMeterUpdatedAt: _date(j,'hourMeterUpdatedAt'),
  odometerBaseKm: _num(j,'odometerBaseKm'), hourMeterBase: _num(j,'hourMeterBase'),
  currentOdometerKm: _num(j,'currentOdometerKm'), deviceDistanceBaseKm: _num(j,'deviceDistanceBaseKm'),
  odometerSource: _str(j,'odometerSource'), updatedAt: _aliasDate(j,'updatedAt','updated_at'));

VehicleMeter parseVehicleMeter(Object? body, String id) {
  final j = _body(body);
  if (_required(j,'vehicleId') != id) _invalid();
  return _meter(j,id);
}

VehicleSensor _sensor(Object? value) {
  final j = _obj(value);
  return VehicleSensor(key: _required(j,'key'), enabled: _bool(j,'enabled') ?? _invalid(),
    slot: _int(j,'slot'), type: _str(j,'type'), sensorId: _str(j,'sensorId'),
    label: _str(j,'label'), rawLabel: _str(j,'rawLabel'));
}

VehicleDeviceConfig _config(Object? value) {
  final j = _obj(value);
  return VehicleDeviceConfig(fuelAnalogInput: _int(j,'fuelAnalogInput'), cutOffDout: _int(j,'cutOffDout'),
    temperatureSlots: [for (var i=1;i<=4;i++) TemperatureSlot(slot: i,
      enabled: _bool(j,'dallasTemperature${i}Enabled'),
      id: _str(j,'dallasTemperatureId$i'), label: _str(j,'dallasTemperatureLabel$i'))]);
}
VehicleDeviceSummary _device(Object? value) {
  final j = _obj(value);
  return VehicleDeviceSummary(id: _required(j,'id'), active: _bool(j,'active') ?? _invalid(),
    externalId: _str(j,'externalId'), dataSourceId: _str(j,'dataSourceId'), model: _str(j,'model'),
    protocol: _str(j,'protocol'), isPlugAndPlay: _bool(j,'isPlugAndPlay'),
    sensors: j['sensors'] == null ? const [] : _list(j,'sensors').map(_sensor),
    config: _nested(j,'config',_config));
}
OdometerSyncSummary _sync(Object? value) {
  final j = _obj(value);
  return OdometerSyncSummary(status: _required(j,'status'), requestId: _str(j,'requestId'),
    historyId: _str(j,'historyId'), publishedAt: _date(j,'publishedAt'),
    respondedAt: _date(j,'respondedAt'), completedAt: _date(j,'completedAt'));
}

Vehicle parseVehicle(Object? body) {
  final j = _body(body), id = _required(_body(body),'id');
  final orgId = _required(j,'organizationId');
  final org = _nested(j,'organization',parseOrganization);
  if (org != null && org.id != orgId) _invalid();
  final groups = _list(j,'groups').map((v) {
    final group = _obj(v);
    if (_required(group,'organizationId') != orgId) _invalid();
    return _required(group,'id');
  }).toList();
  return Vehicle(id: id, organizationId: orgId, organization: org, groupIds: groups,
    active: _bool(j,'active') ?? _invalid(), meter: _meter(j,id),
    plateNumber: _str(j,'plateNumber'), vin: _str(j,'vin'), name: _str(j,'name'),
    type: _nested(j,'vehicleType',parseVehicleType), model: _nested(j,'vehicleModel',parseVehicleModel),
    device: _nested(j,'device',_device), marker: _str(j,'marker'), gpsPlacement: _str(j,'gpsPlacement'),
    color: _str(j,'color'), notes: _str(j,'keterangan'), fuelSource: _str(j,'fuelSource'),
    createdAt: _aliasDate(j,'createdAt','created_at'), updatedAt: _aliasDate(j,'updatedAt','updated_at'),
    odometerSync: _nested(j,'odometerSync',_sync));
}

AdjustmentHistory parseAdjustmentHistory(Object? body, String vehicleId) {
  final j = _body(body), data = _list(_body(body),'data');
  final total = _int(j,'total') ?? _invalid();
  if (total < data.length) _invalid();
  final seen = <String>{};
  final items = data.map((v) {
    final r = _obj(v), id = _required(_obj(v),'id');
    if (!seen.add(id)) _invalid();
    return AdjustmentLog(id: id, editedByEmail: _str(r,'editedByEmail'), createdAt: _date(r,'createdAt'),
      oldOdometerKm: _num(r,'oldOdometerKm'), newOdometerKm: _num(r,'newOdometerKm'),
      oldHourMeter: _num(r,'oldHourMeter'), newHourMeter: _num(r,'newHourMeter'),
      oldOdometerBaseKm: _num(r,'oldOdometerBaseKm'), newOdometerBaseKm: _num(r,'newOdometerBaseKm'),
      oldDeviceDistanceBaseKm: _num(r,'oldDeviceDistanceBaseKm'), newDeviceDistanceBaseKm: _num(r,'newDeviceDistanceBaseKm'));
  });
  return AdjustmentHistory(vehicleId: vehicleId, total: total, items: items);
}
CalibrationResult parseCalibrationResult(Object? body, String id, MeterKind kind) {
  final j = _body(body);
  if (_required(j,'vehicleId') != id) _invalid();
  final value = _num(j,kind == MeterKind.hourMeter ? 'hourMeter' : 'odometerKm') ?? _invalid();
  if (value < 0) _invalid();
  return CalibrationResult(vehicleId: id, kind: kind, value: value,
    calibratedAt: _date(j,'calibratedAt') ?? _invalid(), plateNumber: _str(j,'plateNumber'),
    odometerBaseKm: _num(j,'odometerBaseKm'), hourMeterBase: _num(j,'hourMeterBase'),
    deviceDistanceBaseKm: _num(j,'deviceDistanceBaseKm'), odometerSource: _str(j,'odometerSource'),
    odometerAnchorAt: _date(j,'odometerAnchorAt'));
}
