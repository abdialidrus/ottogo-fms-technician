import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import '../../../domain/device_assignment.dart';
import '../../../domain/vehicle.dart';
import '../../../domain/vehicle_download.dart';

/// Capture from an explicitly selected observed vehicle, not a refreshed
/// vehicle silently substituted after recording. This is not dispatchable.
final class RecordAssignmentParams {
  const RecordAssignmentParams({
    required this.workspace, required this.observedVehicle,
    required this.kind, required this.recordedAt, this.newDeviceId,
  });
  final VehicleWorkspace workspace;
  final Vehicle observedVehicle;
  final AssignmentKind kind;
  final DateTime recordedAt;
  final String? newDeviceId;
}

final class RecordAssignmentIntent
    implements UseCase<AssignmentIntent, RecordAssignmentParams> {
  const RecordAssignmentIntent();

  @override
  Future<Result<AssignmentIntent>> call(RecordAssignmentParams params) async {
    final vehicle = params.observedVehicle;
    if (!params.workspace.includes(vehicle)) {
      return const Result.error(AuthorizationFailure());
    }
    if (!vehicle.active) return const Result.error(InvalidOperationFailure());
    final expected = vehicle.device?.id;
    try {
      return Result.ok(AssignmentIntent(
        workspace: params.workspace, vehicleId: vehicle.id, kind: params.kind,
        recordedAt: params.recordedAt.toUtc(), expectedDeviceId: expected,
        newDeviceId: params.newDeviceId,
      ));
    } on ArgumentError {
      return Result.error(ValidationFailure({'assignment': ['invalid']}));
    }
  }
}

final class ReviewAssignmentParams {
  const ReviewAssignmentParams({
    required this.intent, required this.workspace, required this.observedVehicle,
  });
  final AssignmentIntent intent;
  final VehicleWorkspace workspace;
  final Vehicle observedVehicle;
}

/// No branch grants execution. The observed vehicle is supplied by the
/// caller; this use case does not claim it was freshly read from the server.
final class ReviewAssignmentIntent
    implements UseCase<AssignmentReview, ReviewAssignmentParams> {
  const ReviewAssignmentIntent();

  @override
  Future<Result<AssignmentReview>> call(ReviewAssignmentParams params) async {
    if (!params.workspace.matches(params.intent.workspace)) {
      return const Result.error(AuthorizationFailure());
    }
    return Result.ok(reviewAssignment(params.intent, params.observedVehicle));
  }
}
