import 'dart:async';

import '../../../core/domain/result/result.dart';
import 'fuel_candidate_limits.dart';
import 'fuel_candidate_snapshot.dart';

enum FuelSnapshotPhase { vehicle, master, points }

/// Unique local request context. No server revision or wire parameters.
final class FuelObservationRequest {
  FuelObservationRequest({required this.identity, required this.phase});
  final FuelSnapshotIdentity identity;
  final FuelSnapshotPhase phase;
  @override
  String toString() => 'FuelObservationRequest(redacted)';
}

List<FuelCandidatePoint> _boundedPoints(Iterable<FuelCandidatePoint> input) {
  final rows = <FuelCandidatePoint>[];
  var bytes = 0;
  for (final point in input) {
    if (rows.length >= FuelCandidateLimits.maxPoints) {
      throw ArgumentError('Fuel fixture point collection exceeds limit.');
    }
    bytes += point.logicalBytes;
    if (bytes > FuelCandidateLimits.maxSnapshotBytes) {
      throw ArgumentError('Fuel fixture point collection exceeds budget.');
    }
    rows.add(point);
  }
  return List.unmodifiable(rows);
}

sealed class FuelObservationResponse {
  const FuelObservationResponse(this.request);
  final FuelObservationRequest request;
  @override
  String toString() => 'FuelObservationResponse(redacted)';
}

final class FuelVehicleResponse extends FuelObservationResponse {
  const FuelVehicleResponse({required FuelObservationRequest request, required this.vehicle})
      : super(request);
  final FuelCandidateVehicle vehicle;
}

final class FuelMasterResponse extends FuelObservationResponse {
  FuelMasterResponse({required FuelObservationRequest request, required this.master,
    required Iterable<FuelCandidatePoint> preview})
      : preview = _boundedPoints(preview), super(request);
  final FuelCandidateMaster master;
  final List<FuelCandidatePoint> preview;
}

/// No total, page or server revision is invented for the dedicated endpoint.
final class FuelPointsResponse extends FuelObservationResponse {
  FuelPointsResponse({required FuelObservationRequest request,
    required Iterable<FuelCandidatePoint> points})
      : points = _boundedPoints(points), super(request);
  final List<FuelCandidatePoint> points;
}

/// Source can observe, but cannot cancel or clear the owner's signal.
final class FuelStageCancellation {
  FuelStageCancellation._();
  final _cancelled = Completer<void>();
  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  static (FuelStageCancellation, void Function()) create() {
    final signal = FuelStageCancellation._();
    return (signal, () {
      if (!signal._cancelled.isCompleted) signal._cancelled.complete();
    });
  }
}

/// Fabricated selected-target observations only, not an HTTP adapter.
abstract interface class SyntheticFuelObservationSource {
  Future<Result<FuelVehicleResponse>> vehicle(
    FuelObservationRequest request, FuelStageCancellation cancellation,
  );
  Future<Result<FuelMasterResponse>> master(
    FuelObservationRequest request, FuelStageCancellation cancellation,
  );
  Future<Result<FuelPointsResponse>> points(
    FuelObservationRequest request, FuelStageCancellation cancellation,
  );
}
