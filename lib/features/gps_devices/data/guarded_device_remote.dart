import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/read_failure_bridge.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/scoped_read_client.dart';
import '../../../data/gps_device_contract.dart';
import '../../../domain/gps_device.dart';
import '../domain/gps_read_repository.dart';

/// Unregistered, read only. Unassigned candidates are exposed only through
/// the intersection passed by the trusted bounded inventory traversal.
final class GuardedDeviceRemote implements ScopedDeviceReadRemote {
  GuardedDeviceRemote({
    required ApiClient client, required this.scope,
    required String? Function() token, required bool Function() isScopeCurrent,
    ScopedReadCancellation? cancellation,
  }) : _reader = ScopedReadClient(client: client, origin: scope.account.origin,
       token: token, isScopeCurrent: isScopeCurrent, cancellation: cancellation);

  final ScopedReadClient _reader;
  @override
  final DeviceScope scope;

  Future<T> _get<T>(String path, T Function(Object?) decode,
      {Map<String, Object>? query}) async =>
      unwrapRead(await _reader.get(path, decode, query: query));

  @override
  Future<DevicePage> devices(DeviceQuery query) async {
    if (query.groupId != scope.groupId) {
      throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
    }
    final Map<String, Object> params;
    try {
      params = query.toQuery();
    } on ArgumentError {
      throw const ReadFailureBridge(InvalidOperationFailure());
    }
    return _get('devices', (body) {
      final result = parseDevicePage(body, query);
      if (result.items.any((device) => !scope.includes(device))) {
        throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
      }
      return result;
    }, query: params);
  }

  @override
  Future<GpsDevice> device(String id) async {
    if (!isSafeRecordSegment(id) || id.toLowerCase() == 'unassigned') {
      throw const ReadFailureBridge(InvalidOperationFailure());
    }
    return _get('devices/$id', (body) {
      final result = parseGpsDeviceDetail(body, id);
      if (!scope.includes(result)) {
        throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
      }
      return result;
    });
  }

  @override
  Future<List<UnassignedDevice>> unassigned(Set<String> knownScopedIds) {
    final ids = Set<String>.unmodifiable(knownScopedIds);
    return _get('devices/unassigned', (body) => List<UnassignedDevice>.unmodifiable(
      parseUnassignedDevices(body).where((device) => ids.contains(device.id)),
    ));
  }
}
