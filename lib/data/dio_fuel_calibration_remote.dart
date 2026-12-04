import 'package:dio/dio.dart';
import '../domain/auth.dart';
import '../domain/fuel_calibration.dart';
import '../domain/master_data.dart';
import '../domain/vehicle.dart';
import '../domain/vehicle_download.dart';
import 'dio_auth_gateway.dart';
import 'fuel_calibration_contract.dart';

/// Unregistered, session-scoped read adapter. Group membership is checked
/// against vehicle detail; backend must still enforce authorization.
class DioFuelCalibrationRemote implements FuelCalibrationReadRemote {
  DioFuelCalibrationRemote(this._dio,{required this.vehicleRemote,required this.workspace,
    required this.token,required this.isScopeCurrent});
  final Dio _dio;
  final VehicleReadRemote vehicleRemote;
  final VehicleWorkspace workspace;
  final String Function() token;
  final bool Function() isScopeCurrent;
  void _guard() {
    if(!isScopeCurrent()) throw const FuelFailure(FuelFailureKind.scopeMismatch);
  }
  String _segment(String id) {
    if(id.trim().isEmpty || id=='.' || id=='..' || id.contains('/') || id.contains('\\')) {
      throw ArgumentError('Invalid identifier.');
    }
    return Uri.encodeComponent(id);
  }
  Future<void> _vehicle(String id) async {
    _guard();
    final v=await vehicleRemote.vehicle(id);
    _guard();
    if(v.id!=id || !workspace.includes(v)) throw const FuelFailure(FuelFailureKind.scopeMismatch);
  }
  Future<Object?> _get(String path,[Map<String,Object>? query]) async {
    _guard();
    final credential=token();
    if(credential.trim().isEmpty) throw const AuthFailure(AuthFailureKind.unauthorized);
    try {
      final r=await _dio.get(path,queryParameters:query,
        options:Options(headers:{'Authorization':'Bearer $credential'},validateStatus:(s)=>s==200));
      _guard();
      return r.data;
    } on DioException catch(e) {
      _guard();
      if(e.response?.statusCode==400) throw const FuelFailure(FuelFailureKind.badRequest);
      if(e.response?.statusCode==404) throw const FuelFailure(FuelFailureKind.notFound);
      if(e.response?.statusCode==409) throw const FuelFailure(FuelFailureKind.conflict);
      throw mapAuthFailure(e,login:false);
    }
  }
  @override
  Future<MasterPage<FuelCalibration>> list(FuelCalibrationQuery query) async {
    await _vehicle(query.vehicleId);
    return parseFuelPage(await _get('/api/fuel-calibrations',query.toQuery()),query,workspace.organizationId);
  }
  @override
  Future<FuelCalibration> detail(String vehicleId,String calibrationId) async {
    await _vehicle(vehicleId);
    return parseFuelDetail(await _get('/api/fuel-calibrations/${_segment(calibrationId)}'),
      vehicleId,calibrationId,workspace.organizationId);
  }
  @override
  Future<List<FuelCalibrationPoint>> points(String vehicleId,String calibrationId) async {
    // Points response lacks vehicle/org fields. Verify parent first.
    await detail(vehicleId,calibrationId);
    return parseFuelPoints(await _get('/api/fuel-calibrations/${_segment(calibrationId)}/points'),calibrationId);
  }
}
