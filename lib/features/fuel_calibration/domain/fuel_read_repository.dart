import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/read_failure_bridge.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/fuel_calibration.dart';
import '../../../domain/master_data.dart';
import '../../../domain/master_download.dart';
import '../../../domain/vehicle_download.dart';
import '../../master_data/domain/master_data_repository.dart' show mapMasterFailure;

abstract interface class ScopedFuelReadRemote {
  VehicleWorkspace get workspace;
  Future<Result<MasterPage<FuelCalibration>>> list(FuelCalibrationQuery query);
  Future<Result<FuelCalibrationSnapshot>> snapshot(FuelSelection selection);
}

final class FuelSelection {
  const FuelSelection({required this.vehicleId, required this.calibrationId});
  final String vehicleId;
  final String calibrationId;
}

Failure mapFuelFailure(FuelFailure error) => switch (error.kind) {
  FuelFailureKind.invalidResponse ||
  FuelFailureKind.identityMismatch => const InvalidResponseFailure(),
  FuelFailureKind.scopeMismatch => const AuthorizationFailure(),
  FuelFailureKind.badRequest => ClientFailure(400),
  FuelFailureKind.notFound => const NotFoundFailure(),
  FuelFailureKind.conflict => const ConflictFailure(),
};

/// Stage only: no durable store or permission grant.
final class FuelReadRepository {
  FuelReadRepository({
    required ScopedFuelReadRemote remote,
    required VehicleWorkspace workspace,
    required bool Function() isScopeCurrent,
  }) : _remote = remote, _workspace = workspace, _current = isScopeCurrent;

  final ScopedFuelReadRemote _remote;
  final VehicleWorkspace _workspace;
  final bool Function() _current;
  bool _listing = false;
  bool _loading = false;

  void _guard() {
    if (!_current() || !_workspace.matches(_remote.workspace)) {
      throw const FuelFailure(FuelFailureKind.scopeMismatch);
    }
  }

  Future<Result<T>> _run<T>(Future<T> Function() action) async {
    try {
      _guard();
      final result = await action();
      _guard();
      return Result.ok(result);
    } on ReadFailureBridge catch (error) {
      return Result.error(error.failure);
    } on FuelFailure catch (error) {
      return Result.error(mapFuelFailure(error));
    } on MasterFailure catch (error) {
      return Result.error(mapMasterFailure(error));
    }
  }

  Future<Result<List<FuelCalibration>>> listForVehicle(String vehicleId) async {
    if (_listing || vehicleId.trim().isEmpty) {
      return const Result.error(InvalidOperationFailure());
    }
    _listing = true;
    try {
      return await _run(() => downloadMasterPages<FuelCalibration>((q) async {
        _guard();
        final page = unwrapRead(await _remote.list(FuelCalibrationQuery(
          vehicleId: vehicleId, page: q.page, limit: q.limit,
        )));
        _guard();
        if (page.items.any((c) => c.vehicleId != vehicleId ||
            c.vehicle.organizationId != _workspace.organizationId)) {
          throw const FuelFailure(FuelFailureKind.scopeMismatch);
        }
        return page;
      }, pageSize: 50));
    } finally {
      _listing = false;
    }
  }

  Future<Result<FuelCalibrationSnapshot>> snapshot(FuelSelection selection) async {
    if (_loading || selection.vehicleId.trim().isEmpty ||
        selection.calibrationId.trim().isEmpty) {
      return const Result.error(InvalidOperationFailure());
    }
    _loading = true;
    try {
      return await _run(() async {
        final value = unwrapRead(await _remote.snapshot(selection));
        if (!_workspace.matches(value.workspace) ||
            value.calibration.vehicleId != selection.vehicleId ||
            value.calibration.id != selection.calibrationId) {
          throw const FuelFailure(FuelFailureKind.scopeMismatch);
        }
        return value;
      });
    } finally {
      _loading = false;
    }
  }
}

final class ListFuelCalibrations implements UseCase<List<FuelCalibration>, String> {
  const ListFuelCalibrations(this.repository);
  final FuelReadRepository repository;
  @override
  Future<Result<List<FuelCalibration>>> call(String params) =>
      repository.listForVehicle(params);
}

final class GetFuelSnapshot implements UseCase<FuelCalibrationSnapshot, FuelSelection> {
  const GetFuelSnapshot(this.repository);
  final FuelReadRepository repository;
  @override
  Future<Result<FuelCalibrationSnapshot>> call(FuelSelection params) =>
      repository.snapshot(params);
}
