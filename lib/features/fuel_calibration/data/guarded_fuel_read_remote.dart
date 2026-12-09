import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/read_failure_bridge.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/scoped_read_client.dart';
import '../../../data/fuel_calibration_contract.dart';
import '../../../domain/fuel_calibration.dart';
import '../../../domain/master_data.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';
import '../../../domain/master_failure_mapping.dart';
import '../../vehicles/domain/vehicle_read_repository.dart';
import '../domain/fuel_read_repository.dart';

/// Unregistered. Only three documented GET routes; point writes are absent.
final class GuardedFuelReadRemote implements ScopedFuelReadRemote {
  GuardedFuelReadRemote({
    required ApiClient client,
    required this.workspace,
    required ScopedVehicleReadRemote vehicleRemote,
    required String? Function() token,
    required bool Function() isScopeCurrent,
    ScopedReadCancellation? cancellation,
    required DateTime Function() clock,
  }) : _vehicleRemote = vehicleRemote, _current = isScopeCurrent, _clock = clock,
       _reader = ScopedReadClient(client: client, origin: workspace.account.origin,
         token: token, isScopeCurrent: isScopeCurrent, cancellation: cancellation) {
    if (!workspace.matches(vehicleRemote.workspace)) {
      throw ArgumentError('Fuel and vehicle workspaces must match.');
    }
  }

  @override
  final VehicleWorkspace workspace;
  final ScopedVehicleReadRemote _vehicleRemote;
  final bool Function() _current;
  final DateTime Function() _clock;
  final ScopedReadClient _reader;

  void _guard() {
    if (!_current() || !workspace.matches(_vehicleRemote.workspace)) {
      throw const FuelFailure(FuelFailureKind.scopeMismatch);
    }
  }

  void _id(String id) {
    if (!isSafeRecordSegment(id)) {
      throw const ReadFailureBridge(InvalidOperationFailure());
    }
  }

  Future<void> _vehicle(String id) async {
    _guard();
    _id(id);
    final vehicle = await _vehicleRemote.vehicle(id);
    _guard();
    if (vehicle.id != id || !workspace.includes(vehicle)) {
      throw const FuelFailure(FuelFailureKind.scopeMismatch);
    }
  }

  Future<T> _get<T>(String path, T Function(Object?) decode,
      {Map<String, Object>? query}) async {
    _guard();
    final result = await _reader.get(path, decode, query: query);
    _guard();
    return unwrapRead(result);
  }

  Future<Result<T>> _run<T>(Future<T> Function() action) async {
    try {
      _guard();
      final value = await action();
      _guard();
      return Result.ok(value);
    } on ReadFailureBridge catch (error) {
      return Result.error(error.failure);
    } on FuelFailure catch (error) {
      return Result.error(mapFuelFailure(error));
    } on VehicleFailure catch (error) {
      return Result.error(mapVehicleFailure(error));
    } on MasterFailure catch (error) {
      return Result.error(mapMasterFailure(error));
    }
  }

  @override
  Future<Result<MasterPage<FuelCalibration>>> list(FuelCalibrationQuery query) =>
      _run(() async {
        await _vehicle(query.vehicleId);
        return _get('fuel-calibrations',
          (body) => parseFuelPage(body, query, workspace.organizationId),
          query: query.toQuery());
      });

  @override
  Future<Result<FuelCalibrationSnapshot>> snapshot(FuelSelection selection) =>
      _run(() async {
        final id = selection.calibrationId;
        _id(id);
        await _vehicle(selection.vehicleId);
        final master = await _get('fuel-calibrations/$id',
          (body) => parseFuelDetail(body, selection.vehicleId, id,
            workspace.organizationId));
        // Dedicated point read, not the nested preview. No atomic server
        // revision is documented, so both observations remain unverified.
        final points = await _get('fuel-calibrations/$id/points',
          (body) => parseFuelPoints(body, id));
        return FuelCalibrationSnapshot(workspace: workspace,
          calibration: master, points: points, fetchedAt: _clock().toUtc());
      });
}
