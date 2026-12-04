import 'package:dio/dio.dart';
import '../domain/auth.dart';
import '../domain/master_data.dart';
import '../domain/vehicle.dart';
import 'dio_auth_gateway.dart';
import 'master_data_contract.dart';
import 'vehicle_contract.dart';

/// Unregistered read-only adapter. Explicit session-bound workspace required.
/// Scoped checks supplement, never replace, backend authorization.
class DioVehicleRemote implements VehicleReadRemote {
  DioVehicleRemote(this._dio, {required this.token, required this.organizationId,
    required this.isScopeCurrent, this.groupId}) {
    if (organizationId.trim().isEmpty || (groupId != null && groupId!.trim().isEmpty)) {
      throw ArgumentError('Explicit workspace required.');
    }
  }
  final Dio _dio;
  final String Function() token;
  final String organizationId;
  final String? groupId;
  final bool Function() isScopeCurrent;

  void _guard() {
    if (!isScopeCurrent()) throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
  }
  String _segment(String id) {
    if (id.trim().isEmpty || id == '.' || id == '..' || id.contains('/') || id.contains('\\')) {
      throw ArgumentError('Invalid identifier.');
    }
    return Uri.encodeComponent(id);
  }
  Future<Object?> _get(String path, [Map<String, Object>? query]) async {
    _guard();
    final credential = token();
    if (credential.trim().isEmpty) throw const AuthFailure(AuthFailureKind.unauthorized);
    try {
      final response = await _dio.get(path, queryParameters: query,
        options: Options(headers: {'Authorization': 'Bearer $credential'}));
      _guard();
      return response.data;
    } on DioException catch (e) {
      _guard();
      if (e.response?.statusCode == 400) throw const VehicleFailure(VehicleFailureKind.badRequest);
      if (e.response?.statusCode == 404) throw const VehicleFailure(VehicleFailureKind.notFound);
      throw mapAuthFailure(e,login: false);
    }
  }
  Vehicle _scoped(Object? body) {
    final v = parseVehicle(body);
    if (v.organizationId != organizationId || (groupId != null && !v.groupIds.contains(groupId))) {
      throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
    }
    return v;
  }

  @override
  Future<MasterPage<Vehicle>> vehicles(VehicleQuery q) async {
    if (q.organizationId != organizationId || q.groupId != groupId) {
      throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
    }
    return parseMasterPage(await _get('/api/vehicles',q.toQuery()), q.page, _scoped, nested: true);
  }
  @override
  Future<Vehicle> vehicle(String id) async {
    final result = _scoped(await _get('/api/vehicles/${_segment(id)}'));
    if (result.id != id) throw const VehicleFailure(VehicleFailureKind.invalidResponse);
    return result;
  }
  @override
  Future<Vehicle> byPlate(String plateNumber) async {
    final result = _scoped(await _get('/api/vehicles/by-plate/${_segment(plateNumber)}'));
    if (result.plateNumber?.trim().toUpperCase() != plateNumber.trim().toUpperCase()) {
      throw const VehicleFailure(VehicleFailureKind.invalidResponse);
    }
    return result;
  }
  @override
  Future<VehicleMeter> meter(String id) async {
    // Meter response lacks scope fields. Validate detail first; still not an
    // atomic server authorization check, which remains the backend's job.
    await vehicle(id);
    return parseVehicleMeter(await _get('/api/vehicles/${_segment(id)}/meter'),id);
  }
  @override
  Future<AdjustmentHistory> adjustmentLogs(String id) async {
    await vehicle(id);
    return parseAdjustmentHistory(await _get('/api/vehicles/${_segment(id)}/adjustment-logs'),id);
  }
}
