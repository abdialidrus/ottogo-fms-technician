import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/storage/domain/workspace_admission.dart';
import 'fuel_candidate_limits.dart';
import 'fuel_candidate_ports.dart';
import 'fuel_candidate_snapshot.dart';
import 'fuel_stage_observations.dart';

final class _Abort implements Exception {
  const _Abort(this.failure);
  final Failure failure;
}

/// Pure fabricated staging. Admission is structural and in-process only;
/// request object echoes cannot prove authenticated server provenance.
final class SyntheticFuelStagedRefresh implements SyntheticFuelSnapshotSource {
  SyntheticFuelStagedRefresh({
    required FuelCandidatePartition partition,
    required WorkspaceAdmission admission,
    required WorkspaceTicket ticket,
    required SyntheticFuelObservationSource source,
    required DateTime Function() clock,
  }) : _partition = partition, _admission = admission, _ticket = ticket,
       _source = source, _clock = clock;

  final FuelCandidatePartition _partition;
  final WorkspaceAdmission _admission;
  final WorkspaceTicket _ticket;
  final SyntheticFuelObservationSource _source;
  final DateTime Function() _clock;
  void Function()? _cancel;
  bool _revoked = false;
  bool _clockUncertain = false;
  DateTime? _highWater;

  bool _current(FuelSnapshotIdentity identity) =>
      !_revoked && identity.target.partition == _partition &&
      _admission.accepts(_ticket, _partition.workspace);

  void revoke() {
    _revoked = true;
    _cancel?.call();
  }

  void _guard(FuelSnapshotIdentity identity) {
    if (!_current(identity)) {
      _cancel?.call();
      throw const _Abort(CancelledFailure());
    }
  }

  DateTime _observe(FuelSnapshotIdentity identity) {
    _guard(identity);
    final now = _clock();
    _guard(identity);
    if (!now.isUtc || (_highWater != null && now.isBefore(_highWater!))) {
      _clockUncertain = true;
    }
    if (_clockUncertain) throw const _Abort(SecurityFailure());
    _highWater = now;
    return now;
  }

  Future<(T, FuelObservationInterval)> _observePhase<T extends FuelObservationResponse>(
    FuelSnapshotIdentity identity, FuelSnapshotPhase phase,
    FuelStageCancellation signal,
    Future<Result<T>> Function(FuelObservationRequest, FuelStageCancellation) fetch,
  ) async {
    final request = FuelObservationRequest(identity: identity, phase: phase);
    final from = _observe(identity);
    _guard(identity);
    final result = await fetch(request, signal);
    _guard(identity);
    // Typed failures also sample time. No successful snapshot on failure.
    final through = _observe(identity);
    if (result is Err<T>) throw _Abort(result.failure);
    final response = (result as Ok<T>).value;
    if (!identical(response.request, request)) {
      throw const _Abort(InvalidResponseFailure());
    }
    return (response, FuelObservationInterval(from: from, through: through));
  }

  static void _validatePoints(FuelSnapshotIdentity identity,
    List<FuelCandidatePoint> points, {required int initialBytes}) {
    final seen = <String>{};
    var bytes = initialBytes;
    if (bytes > FuelCandidateLimits.maxSnapshotBytes ||
        points.length > FuelCandidateLimits.maxPoints) {
      throw const _Abort(InvalidOperationFailure());
    }
    for (final point in points) {
      if (point.calibrationId != identity.target.calibrationId) {
        throw const _Abort(InvalidResponseFailure());
      }
      if (!seen.add(point.id)) throw const _Abort(ConflictFailure());
      bytes += point.logicalBytes;
      if (bytes > FuelCandidateLimits.maxSnapshotBytes) {
        throw const _Abort(InvalidOperationFailure());
      }
    }
  }

  Future<(FuelCandidateMaster, FuelObservationInterval)> _master(
    FuelSnapshotIdentity identity, FuelCandidateVehicle vehicle,
    FuelStageCancellation signal,
  ) async {
    final (response, interval) = await _observePhase(
      identity, FuelSnapshotPhase.master, signal, _source.master,
    );
    _guard(identity);
    final master = response.master;
    final target = identity.target;
    if (master.id != target.calibrationId ||
        master.vehicleId != target.vehicleId ||
        master.nestedVehicleId != target.vehicleId ||
        master.organizationId != _partition.workspace.organizationId) {
      throw const _Abort(AuthorizationFailure());
    }
    if (vehicle.active != master.vehicleActive) {
      throw const _Abort(ConflictFailure());
    }
    // Preview is validated independently and discarded before fetching
    // dedicated points. No equality or completeness inference across lists.
    _validatePoints(identity, response.preview,
      initialBytes: 128 + vehicle.logicalBytes + master.logicalBytes);
    return (master, interval);
  }

  @override
  Future<Result<FuelCandidateSnapshot>> stage(FuelSnapshotIdentity identity) async {
    if (!_current(identity)) return const Result.error(AuthorizationFailure());
    if (_cancel != null) return const Result.error(InvalidOperationFailure());
    if (_clockUncertain) return const Result.error(SecurityFailure());
    final (signal, cancel) = FuelStageCancellation.create();
    _cancel = cancel;
    try {
      final (vehicleResponse, vehicleInterval) = await _observePhase(
        identity, FuelSnapshotPhase.vehicle, signal, _source.vehicle,
      );
      _guard(identity);
      final vehicle = vehicleResponse.vehicle;
      final workspace = _partition.workspace;
      if (vehicle.id != identity.target.vehicleId ||
          vehicle.organizationId != workspace.organizationId ||
          !vehicle.groupIds.contains(workspace.groupId)) {
        throw const _Abort(AuthorizationFailure());
      }
      final (master, masterInterval) = await _master(identity, vehicle, signal);
      _guard(identity);
      final (pointsResponse, pointsInterval) = await _observePhase(
        identity, FuelSnapshotPhase.points, signal, _source.points,
      );
      _guard(identity);
      _validatePoints(identity, pointsResponse.points,
        initialBytes: 128 + vehicle.logicalBytes + master.logicalBytes);
      final snapshot = FuelCandidateSnapshot(
        manifest: FuelSnapshotManifest(identity: identity,
          vehicleInterval: vehicleInterval, masterInterval: masterInterval,
          pointsInterval: pointsInterval, pointCount: pointsResponse.points.length),
        vehicle: vehicle, master: master, points: pointsResponse.points,
      );
      _guard(identity);
      return Result.ok(snapshot);
    } on _Abort catch (abort) {
      if (!_current(identity)) {
        cancel();
        return const Result.error(CancelledFailure());
      }
      return Result.error(abort.failure);
    } on ArgumentError {
      if (!_current(identity)) {
        cancel();
        return const Result.error(CancelledFailure());
      }
      return const Result.error(InvalidResponseFailure());
    } on Object {
      if (!_current(identity)) {
        cancel();
        return const Result.error(CancelledFailure());
      }
      rethrow;
    } finally {
      _cancel = null;
    }
  }
}
