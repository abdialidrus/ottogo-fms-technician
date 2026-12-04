import '../domain/fuel_calibration.dart';
import '../domain/master_data.dart';
import 'master_data_contract.dart';

Never _invalid()=>throw const FuelFailure(FuelFailureKind.invalidResponse);
Map<String,dynamic> _object(Object? v)=>v is Map<String,dynamic>?v:_invalid();
Map<String,dynamic> _body(Object? v) {
  final j=_object(v); if(j['success']==false) _invalid(); return j;
}
String _id(Map<String,dynamic> j,String k) {
  final v=j[k]; return v is String && v.trim().isNotEmpty?v:_invalid();
}
String? _text(Map<String,dynamic> j,String k) {
  final v=j[k]; return v==null?null:v is String?v:_invalid();
}
bool _bool(Map<String,dynamic> j,String k) {
  final v=j[k]; return v is bool?v:_invalid();
}
num _num(Map<String,dynamic> j,String k) {
  final v=j[k]; return v is num && v.isFinite?v:_invalid();
}
DateTime _date(Map<String,dynamic> j,String k) {
  final v=_id(j,k);
  if(!RegExp(r'(Z|[+-]\d{2}:\d{2})$').hasMatch(v)) _invalid();
  return DateTime.tryParse(v)?.toUtc() ?? _invalid();
}

FuelCalibrationPoint parseFuelPoint(Object? value) {
  final j=_object(value);
  return FuelCalibrationPoint(id:_id(j,'id'),calibrationId:_id(j,'calibrationId'),
    mv:_num(j,'mv'),liters:_num(j,'liters').toDouble(),active:_bool(j,'active'),createdAt:_date(j,'createdAt'));
}

List<FuelCalibrationPoint> _points(Object? value,String calibrationId) {
  if(value is! List) _invalid();
  final seen=<String>{};
  return List.unmodifiable(value.map((v){
    final p=parseFuelPoint(v);
    if(p.calibrationId!=calibrationId) throw const FuelFailure(FuelFailureKind.identityMismatch);
    if(!seen.add(p.id)) _invalid();
    return p;
  }));
}

FuelCalibration parseFuelCalibration(Object? value,{required String vehicleId,required String organizationId}) {
  final j=_object(value), v=_object(j['vehicle']), id=_id(j,'id');
  if(_id(j,'vehicleId')!=vehicleId || _id(v,'id')!=vehicleId) {
    throw const FuelFailure(FuelFailureKind.identityMismatch);
  }
  if(_id(v,'organizationId')!=organizationId) throw const FuelFailure(FuelFailureKind.scopeMismatch);
  return FuelCalibration(id:id,vehicleId:vehicleId,
    vehicle:CalibrationVehicleSummary(id:vehicleId,organizationId:organizationId,
      active:_bool(v,'active'),plateNumber:_text(v,'plateNumber'),name:_text(v,'name')),
    tankCapacityL:_num(j,'tankCapacityL').toDouble(),active:_bool(j,'active'),
    createdAt:_date(j,'createdAt'),points:_points(j['points'],id));
}

MasterPage<FuelCalibration> parseFuelPage(Object? body,FuelCalibrationQuery query,String organizationId) {
  final seen=<String>{};
  return parseMasterPage<FuelCalibration>(_body(body),PageRequest(page:query.page,limit:query.limit),(v){
    final c=parseFuelCalibration(v,vehicleId:query.vehicleId,organizationId:organizationId);
    if(!seen.add(c.id)) _invalid();
    return c;
  },nested:true);
}

FuelCalibration parseFuelDetail(Object? body,String vehicleId,String calibrationId,String organizationId) {
  final c=parseFuelCalibration(_body(body)['data'],vehicleId:vehicleId,organizationId:organizationId);
  if(c.id!=calibrationId) throw const FuelFailure(FuelFailureKind.identityMismatch);
  return c;
}

List<FuelCalibrationPoint> parseFuelPoints(Object? body,String calibrationId) => _points(_body(body)['data'],calibrationId);

/// Result parsing only. No assumptions about returned ordering or atomicity.
List<FuelCalibrationPoint> parseCreatedFuelPoints(Object? body,String calibrationId) =>
  parseFuelPoints(body,calibrationId);

FuelCalibrationPoint parseUpdatedFuelPoint(Object? body,String calibrationId,String pointId) {
  final p=parseFuelPoint(_body(body)['data']);
  if(p.calibrationId!=calibrationId || p.id!=pointId) {
    throw const FuelFailure(FuelFailureKind.identityMismatch);
  }
  return p;
}

/// Exact, unambiguous acknowledgement candidate only, never proof that a
/// particular request executed; latest GET and operation reconciliation needed.
bool matchesCreatedMeasurements(CreateFuelPointsRequest request,List<FuelCalibrationPoint> result,
    Set<String> originalIds) {
  if(request.points.length!=result.length || result.any((p)=>originalIds.contains(p.id)) ||
    result.map((p)=>p.id).toSet().length!=result.length) return false;
  final matched=<String>{};
  for(final m in request.points) {
    final candidates=result.where(m.matches).toList();
    if(candidates.length!=1 || !matched.add(candidates.single.id)) return false;
  }
  return true;
}
