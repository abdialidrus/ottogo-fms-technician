import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/read_failure_bridge.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/scoped_read_client.dart';
import '../../../data/device_assignment_contract.dart';
import '../../../domain/device_assignment.dart';
import '../../../domain/master_data.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';
import '../../../domain/master_failure_mapping.dart';
import '../../vehicles/domain/vehicle_read_repository.dart';
import '../domain/assignment_history_repository.dart';

/// Unregistered. The mapping verifier must be backed by trusted backend
/// evidence for this exact scope/identity. No resolver exists yet.
final class GuardedAssignmentHistoryRemote implements ScopedAssignmentHistoryRemote {
  GuardedAssignmentHistoryRemote({
    required ApiClient client,
    required this.workspace,
    required ScopedVehicleReadRemote vehicleRemote,
    required String? Function() token,
    required bool Function() isScopeCurrent,
    ScopedReadCancellation? cancellation,
    required bool Function(HistoryIdentity) isTrustedMapping,
    required DateTime Function() clock,
  }) : _vehicleRemote = vehicleRemote, _current = isScopeCurrent,
       _trusted = isTrustedMapping, _clock = clock,
       _reader = ScopedReadClient(client: client, origin: workspace.account.origin,
         token: token, isScopeCurrent: isScopeCurrent, cancellation: cancellation) {
    if (!workspace.matches(vehicleRemote.workspace)) {
      throw ArgumentError('History and vehicle scopes must match.');
    }
  }

  @override
  final VehicleWorkspace workspace;
  final ScopedVehicleReadRemote _vehicleRemote;
  final bool Function() _current;
  final bool Function(HistoryIdentity) _trusted;
  final DateTime Function() _clock;
  final ScopedReadClient _reader;

  void _guard(HistoryIdentity identity) {
    if (!_current() || !workspace.matches(identity.workspace) ||
        !workspace.matches(_vehicleRemote.workspace)) {
      throw const AssignmentFailure(AssignmentFailureKind.scopeMismatch);
    }
    if (!_trusted(identity)) {
      throw const AssignmentFailure(AssignmentFailureKind.unverifiedMapping);
    }
  }

  @override
  Future<Result<DeviceAssignmentHistory>> history(HistoryIdentity identity) async {
    try {
      _guard(identity);
      final id = identity.encodedVehicleId;
      if (!isSafeRecordSegment(id)) {
        return const Result.error(InvalidOperationFailure());
      }
      final vehicle = await _vehicleRemote.vehicle(id);
      _guard(identity);
      if (vehicle.id != id || !workspace.includes(vehicle)) {
        return const Result.error(AuthorizationFailure());
      }
      final result = await _reader.get(
        'vehicles/$id/device-history',
        (body) => parseDeviceAssignmentHistory(body, identity, _clock()),
      );
      _guard(identity);
      return result;
    } on AssignmentFailure catch (error) {
      return Result.error(mapAssignmentFailure(error));
    } on ReadFailureBridge catch (error) {
      return Result.error(error.failure);
    } on VehicleFailure catch (error) {
      return Result.error(mapVehicleFailure(error));
    } on MasterFailure catch (error) {
      return Result.error(mapMasterFailure(error));
    }
  }
}
