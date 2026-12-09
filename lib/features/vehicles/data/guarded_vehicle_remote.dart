import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/read_failure_bridge.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/scoped_read_client.dart';
import '../../../data/master_data_contract.dart';
import '../../../data/vehicle_contract.dart';
import '../../../domain/master_data.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';
import '../domain/vehicle_read_repository.dart';

/// Unregistered transport; retains legacy read signatures solely to reuse
/// reviewed traversal. Typed failures surface at the repository boundary.
final class GuardedVehicleRemote implements ScopedVehicleReadRemote {
  GuardedVehicleRemote({
    required ApiClient client, required this.workspace,
    required String? Function() token, required bool Function() isScopeCurrent,
    ScopedReadCancellation? cancellation,
  }) : _reader = ScopedReadClient(client: client,
       origin: workspace.account.origin, token: token,
       isScopeCurrent: isScopeCurrent, cancellation: cancellation);

  final ScopedReadClient _reader;
  @override
  final VehicleWorkspace workspace;

  Future<T> _get<T>(String path, T Function(Object?) decode,
      {Map<String, Object>? query}) async =>
      unwrapRead(await _reader.get(path, decode, query: query));

  String _id(String id) {
    if (!isSafeRecordSegment(id)) {
      throw const ReadFailureBridge(InvalidOperationFailure());
    }
    return id;
  }

  Vehicle _scoped(Object? body) {
    final vehicle = parseVehicle(body);
    if (!workspace.includes(vehicle)) {
      throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
    }
    return vehicle;
  }

  @override
  Future<MasterPage<Vehicle>> vehicles(VehicleQuery q) async {
    if (q.organizationId != workspace.organizationId || q.groupId != workspace.groupId) {
      throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
    }
    final Map<String, Object> query;
    try {
      query = q.toQuery();
    } on ArgumentError {
      throw const ReadFailureBridge(InvalidOperationFailure());
    }
    return _get('vehicles', (body) => parseMasterPage(
      body, q.page, _scoped, nested: true), query: query);
  }

  @override
  Future<Vehicle> vehicle(String id) => _get('vehicles/${_id(id)}', (body) {
    final value = _scoped(body);
    if (value.id != id) {
      throw const VehicleFailure(VehicleFailureKind.invalidResponse);
    }
    return value;
  });

  @override
  Future<Vehicle> byPlate(String plateNumber) async {
    final plate = plateNumber.trim();
    final match = RegExp(r'^[A-Za-z0-9]+(?:[ -][A-Za-z0-9]+)*$').firstMatch(plate);
    if (match == null || match.end != plate.length || plate.length > 64) {
      throw const ReadFailureBridge(InvalidOperationFailure());
    }
    return _get('vehicles/by-plate/${plate.replaceAll(' ', '%20')}', (body) {
      final value = _scoped(body);
      if (value.plateNumber?.trim().toUpperCase() != plate.toUpperCase()) {
        throw const VehicleFailure(VehicleFailureKind.invalidResponse);
      }
      return value;
    });
  }

  @override
  Future<VehicleMeter> meter(String id) async {
    await vehicle(id);
    return _get('vehicles/${_id(id)}/meter', (body) => parseVehicleMeter(body, id));
  }

  @override
  Future<AdjustmentHistory> adjustmentLogs(String id) async {
    await vehicle(id);
    return _get('vehicles/${_id(id)}/adjustment-logs',
      (body) => parseAdjustmentHistory(body, id));
  }
}
