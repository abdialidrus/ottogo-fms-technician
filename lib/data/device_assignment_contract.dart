import '../domain/device_assignment.dart';
import '../domain/vehicle.dart';
import 'vehicle_contract.dart' show parseOdometerSync;

Never _invalid() => throw const AssignmentFailure(AssignmentFailureKind.invalidResponse);
Map<String,dynamic> _obj(Object? value) =>
  value is Map<String,dynamic> ? value : _invalid();
Map<String,dynamic> _body(Object? value) {
  final j = _obj(value);
  if (j['success'] == false) _invalid();
  return j;
}
String? _text(Map<String,dynamic> j,String k) {
  final v=j[k];
  return v == null ? null : v is String ? v : _invalid();
}
String _id(Map<String,dynamic> j,String k) {
  final v=_text(j,k);
  return v != null && v.trim().isNotEmpty ? v : _invalid();
}
int _numberId(Map<String,dynamic> j,String k) {
  final v=j[k];
  return v is int && v > 0 ? v : _invalid();
}
bool? _bool(Map<String,dynamic> j,String k) {
  final v=j[k];
  return v == null ? null : v is bool ? v : _invalid();
}
DateTime? _date(Map<String,dynamic> j,String k) {
  final v=_text(j,k);
  if (v == null) return null;
  // Reject ambiguous local timestamps. Supplied history includes offset.
  if (!RegExp(r'(Z|[+-]\d{2}:\d{2})$').hasMatch(v)) _invalid();
  return DateTime.tryParse(v)?.toUtc() ?? _invalid();
}
OdometerSyncSummary _sync(Object? body,String vehicleId,String deviceId) {
  final OdometerSyncSummary value;
  try { value=parseOdometerSync(body); }
  on VehicleFailure { _invalid(); }
  // Require explicit matching target for this dispatch result.
  if (value.vehicleId != vehicleId || value.deviceId != deviceId) {
    throw const AssignmentFailure(AssignmentFailureKind.identityMismatch);
  }
  return value;
}

DeviceAssignmentResult parseAttachResult(Object? body,String vehicleId,String deviceId) {
  final j=_body(body);
  if (_id(j,'vehicleId') != vehicleId || _id(j,'deviceId') != deviceId) {
    throw const AssignmentFailure(AssignmentFailureKind.identityMismatch);
  }
  return DeviceAssignmentResult(vehicleId:vehicleId,deviceId:deviceId,
    message:_text(j,'message'),
    odometerSync:j['odometerSync'] == null ? null : _sync(j['odometerSync'],vehicleId,deviceId));
}
DeviceAssignmentResult parseDetachResult(Object? body,String vehicleId,String expectedDeviceId) {
  final j=_body(body);
  if (_id(j,'vehicleId') != vehicleId || _id(j,'deviceId') != expectedDeviceId) {
    throw const AssignmentFailure(AssignmentFailureKind.identityMismatch);
  }
  return DeviceAssignmentResult(vehicleId:vehicleId,deviceId:expectedDeviceId,message:_text(j,'message'));
}
OdometerDispatchResult parseOdometerDispatchResult(Object? body,String vehicleId,String expectedDeviceId) {
  final j=_body(body), n=j['odometerKm'];
  if (_id(j,'vehicleId') != vehicleId) throw const AssignmentFailure(AssignmentFailureKind.identityMismatch);
  if (n is! num || !n.isFinite || n < 0) _invalid();
  return OdometerDispatchResult(vehicleId:vehicleId,odometerKm:n.toDouble(),
    sync:_sync(j['odometerSync'],vehicleId,expectedDeviceId),message:_text(j,'message'));
}

/// The caller must supply a trusted mapping. No decoding, name/plate matching,
/// or inference from the history response itself.
DeviceAssignmentHistory parseDeviceAssignmentHistory(Object? body,HistoryIdentity identity,DateTime fetchedAt) {
  final data=_body(body)['data'];
  if (data is! List) _invalid();
  final seen=<int>{};
  final records=data.map((item) {
    final j=_obj(item), id=_numberId(_obj(item),'ID');
    final v=_numberId(j,'VehicleID'), org=_numberId(j,'OrganizationID');
    if (v != identity.numericVehicleId || org != identity.numericOrganizationId) {
      throw const AssignmentFailure(AssignmentFailureKind.scopeMismatch);
    }
    if (!seen.add(id)) _invalid();
    return DeviceAssignmentRecord(id:id,vehicleId:v,deviceId:_numberId(j,'DeviceID'),organizationId:org,
      active:_bool(j,'Active') ?? _invalid(),assignedAt:_date(j,'AssignedAt') ?? _invalid(),
      unassignedAt:_date(j,'UnassignedAt'),deviceActive:_bool(j,'DeviceActive') ?? _invalid(),
      vehiclePlateNumber:_text(j,'VehiclePlateNumber'),vehicleNumber:_text(j,'VehicleNumber'),
      vehicleName:_text(j,'VehicleName'),vehicleType:_text(j,'VehicleType'),
      organizationName:_text(j,'OrganizationName'),deviceExternalId:_text(j,'DeviceExternalID'),
      deviceSimNumber:_text(j,'DeviceSimNumber'),deviceModel:_text(j,'DeviceModel'),
      deviceProtocol:_text(j,'DeviceProtocol'),isPlugAndPlay:_bool(j,'IsPlugAndPlay'),
      dataSourceName:_text(j,'DataSourceName'),dataSourceCode:_text(j,'DataSourceCode'));
  }).toList();
  records.sort((a,b) => b.assignedAt.compareTo(a.assignedAt));
  return DeviceAssignmentHistory(identity:identity,records:records,fetchedAt:fetchedAt.toUtc());
}
