import '../domain/gps_device.dart';

Never _invalid() => throw const DeviceFailure(DeviceFailureKind.invalidResponse);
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
String? _aliasText(Map<String, dynamic> j, String a, String b) {
  final first = _str(j,a), second = _str(j,b);
  if (first != null && second != null && first != second) _invalid();
  return first ?? second;
}
List<dynamic> _list(Map<String, dynamic> j, String k) {
  final v = j[k];
  return v is List ? v : _invalid();
}
T? _nested<T>(Map<String, dynamic> j, String k, T Function(Object?) parse) =>
  j[k] == null ? null : parse(j[k]);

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
VehicleDeviceSummary parseDeviceSummary(Object? value) {
  final j = _obj(value);
  return VehicleDeviceSummary(id: _required(j,'id'), active: _bool(j,'active') ?? _invalid(),
    externalId: _str(j,'externalId'), dataSourceId: _str(j,'dataSourceId'), model: _str(j,'model'),
    protocol: _str(j,'protocol'), isPlugAndPlay: _bool(j,'isPlugAndPlay'),
    sensors: j['sensors'] == null ? const [] : _list(j,'sensors').map(_sensor),
    config: _nested(j,'config',_config));
}

GpsDevice parseGpsDevice(Object? body) {
  final j = _body(body);
  final seen = <String>{};
  final groups = _list(j,'groups').map((value) {
    final g = _obj(value), id = _required(_obj(value),'id');
    if (!seen.add(id)) _invalid();
    return DeviceGroup(id: id, organizationId: _required(g,'organizationId'),
      active: _bool(g,'active') ?? _invalid(), name: _str(g,'name'), code: _str(g,'code'));
  }).toList();
  return GpsDevice(summary: parseDeviceSummary(j), groups: groups,
    simNumber: _str(j,'simNumber'), notes: _str(j,'keterangan'),
    createdAt: _aliasDate(j,'createdAt','created_at'), updatedAt: _aliasDate(j,'updatedAt','updated_at'),
    editedBy: _aliasText(j,'editedBy','edited_by'));
}

GpsDevice parseGpsDeviceDetail(Object? body, String requestedId) {
  final d = parseGpsDevice(body);
  if (d.id != requestedId) _invalid();
  return d;
}
DevicePage parseDevicePage(Object? body, DeviceQuery query) {
  final items = _list(_body(body),'data').map(parseGpsDevice).toList();
  if (items.length > query.page.limit || items.map((d) => d.id).toSet().length != items.length) {
    throw const DeviceFailure(DeviceFailureKind.inconsistentPage);
  }
  return DevicePage(request: query.page, items: items);
}
List<UnassignedDevice> parseUnassignedDevices(Object? body) {
  final seen = <String>{};
  return List.unmodifiable(_list(_body(body),'data').map((value) {
    final j = _obj(value), id = _required(_obj(value),'id');
    if (!seen.add(id)) _invalid();
    return UnassignedDevice(id: id, active: _bool(j,'active') ?? _invalid(),
      externalId: _str(j,'externalId'), simNumber: _str(j,'simNumber'),
      model: _str(j,'model'), protocol: _str(j,'protocol'));
  }));
}
