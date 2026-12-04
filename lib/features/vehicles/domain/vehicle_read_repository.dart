import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/read_failure_bridge.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/master_data.dart';
import '../../../domain/master_download.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';
import '../../master_data/domain/master_data_repository.dart' show mapMasterFailure;

abstract interface class ScopedVehicleReadRemote implements VehicleReadRemote {
  VehicleWorkspace get workspace;
}

Failure mapVehicleFailure(VehicleFailure error) => switch (error.kind) {
  VehicleFailureKind.badRequest => ClientFailure(400),
  VehicleFailureKind.notFound => const NotFoundFailure(),
  VehicleFailureKind.scopeMismatch => const AuthorizationFailure(),
  VehicleFailureKind.invalidResponse => const InvalidResponseFailure(),
  VehicleFailureKind.mutationBlocked => const InvalidOperationFailure(),
};

/// No store: stage only. Scope must be revalidated transactionally by the
/// future session-owned encrypted persistence layer.
final class VehicleReadRepository {
  VehicleReadRepository({
    required ScopedVehicleReadRemote remote,
    required VehicleWorkspace workspace,
    required bool Function() isScopeCurrent,
    required DateTime Function() clock,
  }) : _remote = remote, _workspace = workspace,
       _current = isScopeCurrent, _clock = clock;

  final ScopedVehicleReadRemote _remote;
  final VehicleWorkspace _workspace;
  final bool Function() _current;
  final DateTime Function() _clock;
  bool _staging = false;

  void _guard() {
    if (!_workspace.matches(_remote.workspace) || !_current()) {
      throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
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
    } on VehicleFailure catch (error) {
      return Result.error(mapVehicleFailure(error));
    } on MasterFailure catch (error) {
      return Result.error(mapMasterFailure(error));
    }
  }

  Future<Result<VehicleSnapshot>> stage() async {
    if (_staging) return const Result.error(InvalidOperationFailure());
    _staging = true;
    try {
      return await _run(() async {
        final vehicles = await downloadMasterPages<Vehicle>((page) async {
          _guard();
          final result = await _remote.vehicles(VehicleQuery(
            page: page, organizationId: _workspace.organizationId,
            groupId: _workspace.groupId,
          ));
          _guard();
          if (result.items.any((v) => !_workspace.includes(v))) {
            throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
          }
          return result;
        }, pageSize: 20);
        return VehicleSnapshot(workspace: _workspace,
          downloadedAt: _clock().toUtc(), vehicles: vehicles);
      });
    } finally {
      _staging = false;
    }
  }

  Future<Result<Vehicle>> detail(String id) => _run(() async {
    final vehicle = await _remote.vehicle(id);
    if (!_workspace.includes(vehicle)) {
      throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
    }
    if (vehicle.id != id) {
      throw const VehicleFailure(VehicleFailureKind.invalidResponse);
    }
    return vehicle;
  });

  Future<Result<Vehicle>> byPlate(String plate) => _run(() async {
    final vehicle = await _remote.byPlate(plate);
    if (!_workspace.includes(vehicle)) {
      throw const VehicleFailure(VehicleFailureKind.scopeMismatch);
    }
    if (vehicle.plateNumber?.trim().toUpperCase() != plate.trim().toUpperCase()) {
      throw const VehicleFailure(VehicleFailureKind.invalidResponse);
    }
    return vehicle;
  });

  Future<Result<VehicleMeter>> meter(String id) => _run(() async {
    final value = await _remote.meter(id);
    if (value.vehicleId != id) {
      throw const VehicleFailure(VehicleFailureKind.invalidResponse);
    }
    return value;
  });

  Future<Result<AdjustmentHistory>> adjustmentLogs(String id) => _run(() async {
    final value = await _remote.adjustmentLogs(id);
    if (value.vehicleId != id) {
      throw const VehicleFailure(VehicleFailureKind.invalidResponse);
    }
    return value;
  });
}

final class StageVehicleSnapshot implements UseCase<VehicleSnapshot, NoParams> {
  const StageVehicleSnapshot(this.repository);
  final VehicleReadRepository repository;
  @override
  Future<Result<VehicleSnapshot>> call(NoParams params) => repository.stage();
}

final class FindVehicleByPlate implements UseCase<Vehicle, String> {
  const FindVehicleByPlate(this.repository);
  final VehicleReadRepository repository;
  @override
  Future<Result<Vehicle>> call(String params) => repository.byPlate(params);
}
