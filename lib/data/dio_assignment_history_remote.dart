import 'package:dio/dio.dart';
import '../domain/auth.dart';
import '../domain/device_assignment.dart';
import '../domain/vehicle.dart';
import '../domain/vehicle_download.dart';
import 'dio_auth_gateway.dart';
import 'device_assignment_contract.dart';

/// Unregistered read-only adapter. Mapping verification must be supplied by a
/// trusted backend-backed resolver; no such resolver is currently documented.
class DioAssignmentHistoryRemote implements AssignmentHistoryRemote {
  DioAssignmentHistoryRemote(this._dio,{required this.vehicleRemote,required this.workspace,
    required this.token,required this.isScopeCurrent,required this.isTrustedMapping,required this.clock});
  final Dio _dio;
  final VehicleReadRemote vehicleRemote;
  final VehicleWorkspace workspace;
  final String Function() token;
  final bool Function() isScopeCurrent;
  final bool Function(HistoryIdentity) isTrustedMapping;
  final DateTime Function() clock;
  void _guard(HistoryIdentity identity) {
    if (!isScopeCurrent() || !workspace.matches(identity.workspace)) {
      throw const AssignmentFailure(AssignmentFailureKind.scopeMismatch);
    }
    if (!isTrustedMapping(identity)) throw const AssignmentFailure(AssignmentFailureKind.unverifiedMapping);
  }
  @override
  Future<DeviceAssignmentHistory> history(HistoryIdentity identity) async {
    _guard(identity);
    final id=identity.encodedVehicleId;
    if (id.trim().isEmpty || id == '.' || id == '..' || id.contains('/') || id.contains('\\')) {
      throw ArgumentError('Invalid vehicle identifier.');
    }
    final vehicle=await vehicleRemote.vehicle(id);
    _guard(identity);
    if (vehicle.id != id || !workspace.includes(vehicle)) {
      throw const AssignmentFailure(AssignmentFailureKind.scopeMismatch);
    }
    final credential=token();
    if (credential.trim().isEmpty) throw const AuthFailure(AuthFailureKind.unauthorized);
    try {
      final response=await _dio.get('/api/vehicles/${Uri.encodeComponent(id)}/device-history',
        options:Options(headers:{'Authorization':'Bearer $credential'}));
      _guard(identity);
      return parseDeviceAssignmentHistory(response.data,identity,clock());
    } on DioException catch (e) {
      _guard(identity);
      if (e.response?.statusCode == 400) throw const AssignmentFailure(AssignmentFailureKind.badRequest);
      if (e.response?.statusCode == 404) throw const AssignmentFailure(AssignmentFailureKind.notFound);
      throw mapAuthFailure(e,login:false);
    }
  }
}
