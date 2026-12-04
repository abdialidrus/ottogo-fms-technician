import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/read_failure_bridge.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/device_download.dart';
import '../../../domain/gps_device.dart';

abstract interface class ScopedDeviceReadRemote implements DeviceReadRemote {
  DeviceScope get scope;
}

Failure mapDeviceFailure(DeviceFailure error) => switch (error.kind) {
  DeviceFailureKind.badRequest => ClientFailure(400),
  DeviceFailureKind.notFound => const NotFoundFailure(),
  DeviceFailureKind.scopeMismatch => const AuthorizationFailure(),
  DeviceFailureKind.invalidResponse => const InvalidResponseFailure(),
  DeviceFailureKind.inconsistentPage => const ConflictFailure(),
  DeviceFailureKind.downloadLimit ||
  DeviceFailureKind.paginationUnverified => const InvalidOperationFailure(),
};

/// Reuse bounded, candidate-only traversal. No store or completeness upgrade.
final class GpsReadRepository {
  GpsReadRepository({
    required ScopedDeviceReadRemote remote,
    required DeviceScope scope,
    required bool Function() isScopeCurrent,
    required DateTime Function() clock,
  }) : _remote = remote, _scope = scope, _current = isScopeCurrent,
       _downloader = DeviceInventoryRepository(
         remote: remote, scope: scope,
         isScopeCurrent: () => scope.matches(remote.scope) && isScopeCurrent(),
         clock: clock,
       );

  final ScopedDeviceReadRemote _remote;
  final DeviceScope _scope;
  final bool Function() _current;
  final DeviceInventoryRepository _downloader;
  bool _staging = false;

  void _guard() {
    if (!_scope.matches(_remote.scope) || !_current()) {
      throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
    }
  }

  Future<Result<T>> _run<T>(Future<T> Function() action) async {
    try {
      _guard();
      final value = await action();
      _guard();
      return Result.ok(value);
    } on ReadFailureBridge catch (error) {
      return Result.error(error.failure);
    } on DeviceFailure catch (error) {
      return Result.error(mapDeviceFailure(error));
    }
  }

  Future<Result<DeviceDownloadCandidate>> stage() async {
    if (_staging) return const Result.error(InvalidOperationFailure());
    _staging = true;
    try {
      return await _run(() => _downloader.stage());
    } finally {
      _staging = false;
    }
  }

  Future<Result<GpsDevice>> detail(String id) => _run(() async {
    final device = await _remote.device(id);
    if (!_scope.includes(device)) {
      throw const DeviceFailure(DeviceFailureKind.scopeMismatch);
    }
    if (device.id != id) {
      throw const DeviceFailure(DeviceFailureKind.invalidResponse);
    }
    return device;
  });
}

final class StageGpsInventory implements UseCase<DeviceDownloadCandidate, NoParams> {
  const StageGpsInventory(this.repository);
  final GpsReadRepository repository;
  @override
  Future<Result<DeviceDownloadCandidate>> call(NoParams params) => repository.stage();
}

final class GetGpsDevice implements UseCase<GpsDevice, String> {
  const GetGpsDevice(this.repository);
  final GpsReadRepository repository;
  @override
  Future<Result<GpsDevice>> call(String params) => repository.detail(params);
}
