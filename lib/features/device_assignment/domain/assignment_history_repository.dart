import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/device_assignment.dart';
import '../../../domain/vehicle_download.dart';

abstract interface class ScopedAssignmentHistoryRemote {
  VehicleWorkspace get workspace;
  Future<Result<DeviceAssignmentHistory>> history(HistoryIdentity identity);
}

Failure mapAssignmentFailure(AssignmentFailure error) => switch (error.kind) {
  AssignmentFailureKind.invalidResponse ||
  AssignmentFailureKind.identityMismatch => const InvalidResponseFailure(),
  AssignmentFailureKind.scopeMismatch => const AuthorizationFailure(),
  AssignmentFailureKind.badRequest => ClientFailure(400),
  AssignmentFailureKind.notFound => const NotFoundFailure(),
  AssignmentFailureKind.conflict => const ConflictFailure(),
  AssignmentFailureKind.unverifiedMapping => const InvalidOperationFailure(),
};

/// Transient history only; no storage or operation attribution.
final class AssignmentHistoryRepository {
  const AssignmentHistoryRepository({
    required ScopedAssignmentHistoryRemote remote,
    required VehicleWorkspace workspace,
    required bool Function() isScopeCurrent,
  }) : _remote = remote, _workspace = workspace, _current = isScopeCurrent;

  final ScopedAssignmentHistoryRemote _remote;
  final VehicleWorkspace _workspace;
  final bool Function() _current;

  bool _allows(HistoryIdentity identity) =>
      _current() && _workspace.matches(_remote.workspace) &&
      _workspace.matches(identity.workspace);

  Future<Result<DeviceAssignmentHistory>> history(HistoryIdentity identity) async {
    if (!_allows(identity)) return const Result.error(AuthorizationFailure());
    final result = await _remote.history(identity);
    if (!_allows(identity)) return const Result.error(AuthorizationFailure());
    if (result case Ok<DeviceAssignmentHistory>(:final value)) {
      final actual = value.identity;
      if (!_workspace.matches(actual.workspace) ||
          actual.encodedVehicleId != identity.encodedVehicleId ||
          actual.numericVehicleId != identity.numericVehicleId ||
          actual.numericOrganizationId != identity.numericOrganizationId ||
          value.records.any((row) =>
              row.vehicleId != identity.numericVehicleId ||
              row.organizationId != identity.numericOrganizationId)) {
        return const Result.error(InvalidResponseFailure());
      }
    }
    return result;
  }
}

final class GetAssignmentHistory
    implements UseCase<DeviceAssignmentHistory, HistoryIdentity> {
  const GetAssignmentHistory(this.repository);
  final AssignmentHistoryRepository repository;

  @override
  Future<Result<DeviceAssignmentHistory>> call(HistoryIdentity params) =>
      repository.history(params);
}
