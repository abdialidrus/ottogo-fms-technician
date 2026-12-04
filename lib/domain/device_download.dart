import 'gps_device.dart';
import 'master_data.dart';

/// Candidate only: empty page observed does not establish completeness.
/// No total, server revision or terminal-page contract is documented.
class DeviceDownloadCandidate {
  DeviceDownloadCandidate({required this.scope, required this.downloadedAt,
    required Iterable<GpsDevice> devices, required Iterable<UnassignedDevice> unassigned})
    : devices = List.unmodifiable(devices), unassigned = List.unmodifiable(unassigned);
  final DeviceScope scope;
  final DateTime downloadedAt;
  final List<GpsDevice> devices;
  final List<UnassignedDevice> unassigned;
  bool get completenessVerified => false;
}

/// No persistence or publication while completeness and scope are unverified.
/// Caller may use synthetic data for development tests only.
class DeviceInventoryRepository {
  DeviceInventoryRepository({required this.remote, required this.scope,
    required this.isScopeCurrent, required this.clock});
  final DeviceReadRemote remote;
  final DeviceScope scope;
  final bool Function() isScopeCurrent;
  final DateTime Function() clock;
  bool _refreshing = false;
  void _guard() {
    if (!isScopeCurrent()) throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
  }
  Future<DeviceDownloadCandidate> stage({int pageSize = 10, int maxPages = 200,
    int maxRecords = 10000}) async {
    if (pageSize < 1 || maxPages < 1 || maxRecords < 1) throw ArgumentError('Invalid bounds.');
    if (_refreshing) throw StateError('Device download already running.');
    _guard();
    _refreshing = true;
    try {
      final seen = <String>{}, devices = <GpsDevice>[];
      for (var n=1; n<=maxPages; n++) {
        _guard();
        final request = PageRequest(page: n, limit: pageSize);
        final result = await remote.devices(DeviceQuery(page: request, groupId: scope.groupId));
        _guard();
        if (result.request.page != n || result.request.limit != pageSize ||
            result.items.length > pageSize) {
          throw const DeviceFailure(DeviceFailureKind.inconsistentPage);
        }
        if (result.items.isEmpty) {
          final candidates = await remote.unassigned(Set.unmodifiable(seen));
          _guard();
          final candidateIds = <String>{};
          for (final candidate in candidates) {
            if (!seen.contains(candidate.id)) throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
            if (!candidateIds.add(candidate.id)) throw const DeviceFailure(DeviceFailureKind.inconsistentPage);
          }
          return DeviceDownloadCandidate(scope: scope, downloadedAt: clock().toUtc(),
            devices: devices, unassigned: candidates);
        }
        for (final d in result.items) {
          if (!scope.includes(d)) throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
          if (!seen.add(d.id)) throw const DeviceFailure(DeviceFailureKind.inconsistentPage);
          devices.add(d);
          if (devices.length > maxRecords) throw const DeviceFailure(DeviceFailureKind.downloadLimit);
        }
        // Even a short page is not treated as terminal.
      }
      throw const DeviceFailure(DeviceFailureKind.downloadLimit);
    } finally {
      _refreshing = false;
    }
  }
}
