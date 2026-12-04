import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../domain/master_data.dart';
import '../../../domain/master_download.dart';
import 'master_data_remote.dart';

/// Preserve the typed failure through the existing bounded traversal.
final class _DownloadAborted implements Exception {
  const _DownloadAborted(this.failure);
  final Failure failure;
}

Failure mapMasterFailure(MasterFailure failure) => switch (failure.kind) {
  MasterFailureKind.invalidResponse => const InvalidResponseFailure(),
  MasterFailureKind.inconsistentPagination => const ConflictFailure(),
  MasterFailureKind.downloadLimit => const InvalidOperationFailure(),
  MasterFailureKind.scopeMismatch => const AuthorizationFailure(),
  MasterFailureKind.storage => const StorageFailure(),
};

/// Stage four complete observed datasets in memory. This is deliberately
/// not a persistence API; a session-owned encrypted store must implement
/// atomic scope/epoch validation and publication later.
final class ScopedMasterDataRepository {
  ScopedMasterDataRepository({
    required ScopedMasterDataRemote remote,
    required MasterScope scope,
    required bool Function() isScopeCurrent,
    required DateTime Function() clock,
  }) : _remote = remote,
       _scope = scope,
       _isScopeCurrent = isScopeCurrent,
       _clock = clock;

  final ScopedMasterDataRemote _remote;
  final MasterScope _scope;
  final bool Function() _isScopeCurrent;
  final DateTime Function() _clock;
  bool _refreshing = false;

  void _guard() {
    if (!_scope.matches(_remote.scope) || !_isScopeCurrent()) {
      throw const _DownloadAborted(AuthorizationFailure());
    }
  }

  Future<Result<MasterSnapshot>> stageSnapshot() async {
    if (_refreshing) {
      return const Result.error(InvalidOperationFailure());
    }
    _refreshing = true;
    try {
      _guard();
      Future<MasterPage<T>> page<T extends MasterRecord>(
        Future<Result<MasterPage<T>>> Function(PageRequest) fetch,
        PageRequest query,
      ) async {
        _guard();
        final result = await fetch(query);
        _guard();
        return switch (result) {
          Ok<MasterPage<T>>(:final value) => value,
          Err<MasterPage<T>>(:final failure) =>
            throw _DownloadAborted(failure),
        };
      }

      final organizations = await downloadMasterPages<Organization>(
        (q) => page(_remote.organizations, q), pageSize: 50,
      );
      final models = await downloadMasterPages<VehicleModel>(
        (q) => page(_remote.vehicleModels, q), pageSize: 50,
      );
      final types = await downloadMasterPages<VehicleType>(
        (q) => page(_remote.vehicleTypes, q), pageSize: 50,
      );
      final sources = await downloadMasterPages<DataSource>(
        (q) => page(_remote.dataSources, q), pageSize: 10,
      );
      final snapshot = MasterSnapshot(
        scope: _scope, downloadedAt: _clock().toUtc(),
        organizations: organizations, vehicleModels: models,
        vehicleTypes: types, dataSources: sources,
      );
      _guard();
      return Result.ok(snapshot);
    } on _DownloadAborted catch (failure) {
      return Result.error(failure.failure);
    } on MasterFailure catch (failure) {
      return Result.error(mapMasterFailure(failure));
    } finally {
      _refreshing = false;
    }
  }

  Future<Result<T>> _detail<T>(Future<Result<T>> Function() load) async {
    try {
      _guard();
      final result = await load();
      _guard();
      return result;
    } on _DownloadAborted catch (failure) {
      return Result.error(failure.failure);
    }
  }

  Future<Result<Organization>> organization(String id) =>
      _detail(() => _remote.organization(id));

  Future<Result<DataSource>> dataSource(String id) =>
      _detail(() => _remote.dataSource(id));
}
