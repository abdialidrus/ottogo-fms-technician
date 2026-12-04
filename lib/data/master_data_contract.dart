import '../domain/master_data.dart';

Never _invalid() => throw const MasterFailure(MasterFailureKind.invalidResponse);
Map<String, dynamic> _obj(Object? value) => value is Map<String, dynamic> ? value : _invalid();
String _text(Map<String, dynamic> json, String key) {
  final v = json[key];
  return v is String && v.trim().isNotEmpty ? v : _invalid();
}
String? _optionalText(Map<String, dynamic> json, String key) {
  final v = json[key];
  return v == null ? null : v is String ? v : _invalid();
}
bool _bool(Map<String, dynamic> json, String key) {
  final v = json[key];
  return v is bool ? v : _invalid();
}
bool? _optionalBool(Map<String, dynamic> json, String key) =>
  json[key] == null ? null : _bool(json, key);
double? _number(Map<String, dynamic> json, String key) {
  final v = json[key];
  return v == null ? null : v is num && v.isFinite ? v.toDouble() : _invalid();
}
int _integer(Map<String, dynamic> json, String key) {
  final v = json[key];
  return v is int ? v : _invalid();
}
DateTime? _date(Map<String, dynamic> json, String key) {
  final v = _optionalText(json, key);
  if (v == null) return null;
  return DateTime.tryParse(v) ?? _invalid();
}
Map<String, dynamic> _response(Object? value) {
  final json = _obj(value);
  if (json['success'] == false) _invalid();
  return json;
}

Organization parseOrganization(Object? value) {
  final j = _obj(value);
  // Deliberately ignore nested users, including email and profile data.
  return Organization(id: _text(j, 'id'), name: _text(j, 'name'), code: _text(j, 'code'),
    active: _bool(j, 'active'), logo: _optionalText(j, 'logo'),
    autoRequestEnabled: _optionalBool(j, 'autoRequestEnabled'),
    deactivationReason: _optionalText(j, 'deactivationReason'));
}
VehicleModel parseVehicleModel(Object? value) {
  final j = _obj(value);
  return VehicleModel(id: _text(j, 'id'), brand: _text(j, 'brand'), model: _text(j, 'model'),
    active: _bool(j, 'active'), tankCapacityL: _number(j, 'tankCapacityL'),
    defaultLowPercent: _number(j, 'defaultLowPercent'), defaultReserveL: _number(j, 'defaultReserveL'),
    createdAt: _date(j, 'createdAt'));
}
VehicleType parseVehicleType(Object? value) {
  final j = _obj(value);
  return VehicleType(id: _text(j, 'id'), code: _text(j, 'code'), name: _text(j, 'name'),
    active: _bool(j, 'active'), marker: _optionalText(j, 'marker'), createdAt: _date(j, 'createdAt'));
}
DataSource parseDataSource(Object? value) {
  final j = _obj(value);
  return DataSource(id: _text(j, 'id'), name: _text(j, 'name'), code: _text(j, 'code'),
    type: _text(j, 'type'), createdAt: _date(j, 'createdAt'));
}
Organization parseOrganizationDetail(Object? body, String requestedId) {
  final item = parseOrganization(_response(body)['data']);
  if (item.id != requestedId) _invalid();
  return item;
}
DataSource parseDataSourceDetail(Object? body, String requestedId) {
  final item = parseDataSource(_response(body));
  if (item.id != requestedId) _invalid();
  return item;
}

MasterPage<T> parseMasterPage<T extends MasterRecord>(Object? body, PageRequest request,
    T Function(Object?) parse, {required bool nested}) {
  final json = _response(body);
  final data = json['data'];
  if (data is! List) _invalid();
  final meta = nested ? _obj(json['pagination']) : json;
  final total = _integer(meta, 'total');
  final page = nested ? _integer(meta, 'page') : request.page;
  final limit = nested ? _integer(meta, 'limit') : request.limit;
  // Reject placeholder examples (zero page/limit, non-empty data with total zero).
  if (total < 0 || page != request.page || limit < 1 || data.length > limit ||
      data.length > total) {
    throw const MasterFailure(MasterFailureKind.inconsistentPagination);
  }
  return MasterPage<T>(items: data.map(parse), total: total, page: page, limit: limit,
    metadataFromServer: nested);
}

/// Explicit allow-list for local storage. No raw API bodies or nested users.
Map<String, Object?> encodeOrganization(Organization v) => {
  'id': v.id, 'name': v.name, 'code': v.code, 'active': v.active,
  'logo': v.logo, 'autoRequestEnabled': v.autoRequestEnabled,
  'deactivationReason': v.deactivationReason,
};
Map<String, Object?> encodeVehicleModel(VehicleModel v) => {
  'id': v.id, 'brand': v.brand, 'model': v.model, 'active': v.active,
  'tankCapacityL': v.tankCapacityL, 'defaultLowPercent': v.defaultLowPercent,
  'defaultReserveL': v.defaultReserveL, 'createdAt': v.createdAt?.toIso8601String(),
};
Map<String, Object?> encodeVehicleType(VehicleType v) => {
  'id': v.id, 'code': v.code, 'name': v.name, 'active': v.active,
  'marker': v.marker, 'createdAt': v.createdAt?.toIso8601String(),
};
Map<String, Object?> encodeDataSource(DataSource v) => {
  'id': v.id, 'name': v.name, 'code': v.code, 'type': v.type,
  'createdAt': v.createdAt?.toIso8601String(),
};
