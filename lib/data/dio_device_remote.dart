import 'package:dio/dio.dart';
import '../domain/auth.dart';
import '../domain/gps_device.dart';
import 'dio_auth_gateway.dart';
import 'gps_device_contract.dart';

/// Not registered in the app. Scope must come from a validated live session.
/// No organization query is invented; only groupId is documented.
class DioDeviceRemote implements DeviceReadRemote {
  DioDeviceRemote(this._dio, {required this.scope, required this.token, required this.isScopeCurrent});
  final Dio _dio;
  final DeviceScope scope;
  final String Function() token;
  final bool Function() isScopeCurrent;
  void _guard() {
    if (!isScopeCurrent()) throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
  }
  Future<Object?> _get(String path, [Map<String,Object>? query]) async {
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
      if (e.response?.statusCode == 400) throw const DeviceFailure(DeviceFailureKind.badRequest);
      if (e.response?.statusCode == 404) throw const DeviceFailure(DeviceFailureKind.notFound);
      throw mapAuthFailure(e, login: false);
    }
  }
  @override
  Future<DevicePage> devices(DeviceQuery query) async {
    if (query.groupId != scope.groupId) throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
    final result = parseDevicePage(await _get('/api/devices', query.toQuery()), query);
    if (result.items.any((d) => !scope.includes(d))) {
      throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
    }
    return result;
  }
  @override
  Future<GpsDevice> device(String id) async {
    if (id.trim().isEmpty || id == '.' || id == '..' || id == 'unassigned' ||
      id.contains('/') || id.contains('\\')) throw ArgumentError('Invalid device identifier.');
    final result = parseGpsDeviceDetail(await _get('/api/devices/${Uri.encodeComponent(id)}'),id);
    if (!scope.includes(result)) throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
    return result;
  }
  @override
  Future<List<UnassignedDevice>> unassigned(Set<String> knownScopedIds) async {
    _guard();
    final ids = Set<String>.of(knownScopedIds);
    // Never expose candidate records outside the previously validated full inventory.
    final result = parseUnassignedDevices(await _get('/api/devices/unassigned'));
    return result.where((d) => ids.contains(d.id)).toList(growable: false);
  }
}
