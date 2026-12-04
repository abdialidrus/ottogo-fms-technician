import 'master_data.dart';
import 'master_download.dart';
import 'vehicle.dart';

/// Explicit workspace partition, not an authorization grant. Caller must
/// coordinate session generation and validated organization/group entitlement.
class VehicleWorkspace {
  VehicleWorkspace({required this.account, required this.organizationId, this.groupId}) {
    if (organizationId.trim().isEmpty || (groupId != null && groupId!.trim().isEmpty)) {
      throw ArgumentError('Invalid workspace.');
    }
  }
  final MasterScope account;
  final String organizationId;
  final String? groupId;
  bool matches(VehicleWorkspace other) => account.matches(other.account) &&
    organizationId == other.organizationId && groupId == other.groupId;
  bool includes(Vehicle vehicle) => vehicle.organizationId == organizationId &&
    (groupId == null || vehicle.groupIds.contains(groupId));
}

class VehicleSnapshot {
  VehicleSnapshot({required this.workspace, required this.downloadedAt, required Iterable<Vehicle> vehicles})
    : vehicles = List.unmodifiable(vehicles) {
    final seen = <String>{};
    for (final item in this.vehicles) {
      if (!workspace.includes(item)) throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
      if (!seen.add(item.id)) throw const MasterFailure(MasterFailureKind.inconsistentPagination);
    }
  }
  final VehicleWorkspace workspace;
  final DateTime downloadedAt;
  final List<Vehicle> vehicles;
}

/// Production implementation must be encrypted, scoped, atomic and coordinated
/// with session revocation. No plaintext operational adapter is supplied.
abstract interface class VehicleSnapshotStore {
  Future<VehicleSnapshot?> read(VehicleWorkspace workspace);
  Future<void> replace(VehicleSnapshot snapshot);
}

class VehicleInventoryRepository {
  VehicleInventoryRepository({required this.remote, required this.store, required this.workspace,
    required this.isScopeCurrent, required this.clock});
  final VehicleReadRemote remote;
  final VehicleSnapshotStore store;
  final VehicleWorkspace workspace;
  final bool Function() isScopeCurrent;
  final DateTime Function() clock;
  bool _refreshing = false;

  void _guard() {
    if (!isScopeCurrent()) throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
  }
  Future<VehicleSnapshot?> readLocal() async {
    _guard();
    final snapshot = await store.read(workspace);
    _guard();
    if (snapshot != null && !snapshot.workspace.matches(workspace)) {
      throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
    }
    return snapshot;
  }

  Future<List<Vehicle>> findLocal(String identifier) async {
    final snapshot = await readLocal();
    final result = localPlateMatches(snapshot?.vehicles ?? const [], workspace.organizationId, identifier);
    _guard();
    return result;
  }

  Future<VehicleSnapshot> refresh() async {
    if (_refreshing) throw StateError('Vehicle refresh already running.');
    _guard();
    _refreshing = true;
    try {
      final vehicles = await downloadMasterPages<Vehicle>((page) async {
        _guard();
        final result = await remote.vehicles(VehicleQuery(page: page,
          organizationId: workspace.organizationId, groupId: workspace.groupId));
        _guard();
        if (result.items.any((v) => !workspace.includes(v))) {
          throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
        }
        return result;
      }, pageSize: 20);
      final snapshot = VehicleSnapshot(workspace: workspace,
        downloadedAt: clock().toUtc(), vehicles: vehicles);
      _guard();
      await store.replace(snapshot);
      _guard();
      return snapshot;
    } finally {
      _refreshing = false;
    }
  }
}
