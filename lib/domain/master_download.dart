import 'master_data.dart';

/// Strict page traversal detects obvious drift; it cannot prove a server-side
/// point-in-time snapshot without a server revision/cursor contract.
Future<List<T>> downloadMasterPages<T extends MasterRecord>(
    Future<MasterPage<T>> Function(PageRequest) fetch,
    {required int pageSize, int maxPages = 200, int maxRecords = 10000}) async {
  if (pageSize < 1 || maxPages < 1 || maxRecords < 1) throw ArgumentError('Invalid download bounds.');
  final items = <T>[];
  final seen = <String>{};
  int? expectedTotal, effectiveLimit;
  var nextLimit = pageSize;
  for (var page = 1; page <= maxPages; page++) {
    final result = await fetch(PageRequest(page: page, limit: nextLimit));
    if (result.page != page || result.limit < 1 || result.total < 0 ||
        result.items.length > result.limit) {
      throw const MasterFailure(MasterFailureKind.inconsistentPagination);
    }
    expectedTotal ??= result.total;
    effectiveLimit ??= result.limit;
    if (result.total != expectedTotal || result.limit != effectiveLimit) {
      throw const MasterFailure(MasterFailureKind.inconsistentPagination);
    }
    if (result.total > maxRecords) throw const MasterFailure(MasterFailureKind.downloadLimit);
    // A nested response can report a server-clamped limit on the first page.
    // For root-total responses a short non-final page fails closed.
    nextLimit = result.limit;
    final remaining = expectedTotal - items.length;
    final requiredCount = remaining < result.limit ? remaining : result.limit;
    if (remaining < 0 || result.items.length != requiredCount) {
      throw const MasterFailure(MasterFailureKind.inconsistentPagination);
    }
    for (final item in result.items) {
      if (!seen.add(item.id)) throw const MasterFailure(MasterFailureKind.inconsistentPagination);
      items.add(item);
    }
    if (items.length == expectedTotal) return List.unmodifiable(items);
  }
  throw const MasterFailure(MasterFailureKind.downloadLimit);
}

/// All datasets are staged in memory and committed once. Scope guard must be
/// supplied by the authenticated application; never derive access from IDs alone.
class MasterDataRepository {
  MasterDataRepository({required this.remote, required this.store,
    required this.scope, required this.isScopeCurrent, required this.clock});
  final MasterDataRemote remote;
  final MasterSnapshotStore store;
  final MasterScope scope;
  final bool Function() isScopeCurrent;
  final DateTime Function() clock;
  bool _refreshing = false;

  void _guard() {
    if (!isScopeCurrent()) throw const MasterFailure(MasterFailureKind.scopeMismatch);
  }

  Future<MasterSnapshot?> readLocal() async {
    _guard();
    final result = await store.read(scope);
    _guard();
    if (result != null && !result.scope.matches(scope)) {
      throw const MasterFailure(MasterFailureKind.scopeMismatch);
    }
    return result;
  }

  Future<MasterSnapshot> refresh() async {
    if (_refreshing) throw StateError('Master refresh already running.');
    _guard();
    _refreshing = true;
    try {
      Future<MasterPage<T>> guarded<T extends MasterRecord>(
          Future<MasterPage<T>> Function(PageRequest) fetch, PageRequest q) async {
        _guard();
        final result = await fetch(q);
        _guard();
        return result;
      }
      final organizations = await downloadMasterPages<Organization>(
        (q) => guarded(remote.organizations, q), pageSize: 50);
      final models = await downloadMasterPages<VehicleModel>(
        (q) => guarded(remote.vehicleModels, q), pageSize: 50);
      final types = await downloadMasterPages<VehicleType>(
        (q) => guarded(remote.vehicleTypes, q), pageSize: 50);
      final sources = await downloadMasterPages<DataSource>(
        (q) => guarded(remote.dataSources, q), pageSize: 10);
      final snapshot = MasterSnapshot(scope: scope, downloadedAt: clock().toUtc(),
        organizations: organizations, vehicleModels: models, vehicleTypes: types, dataSources: sources);
      _guard();
      await store.replace(snapshot);
      _guard();
      return snapshot;
    } finally {
      _refreshing = false;
    }
  }
}
