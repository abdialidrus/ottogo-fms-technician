import 'dart:async';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import 'work_candidate_evidence.dart';
import 'work_candidate_identity.dart';
import 'work_capture_requests.dart';

/// One exact local phase. Identity echo is only structural correlation.
final class WorkCaptureObservationRequest {
  WorkCaptureObservationRequest({required this.command, required this.item,
    required DateTime observedAt})
    : observedAt = WorkCandidateLimits.utc(observedAt) {
    if (!command.items.any((entry) => identical(entry, item))) {
      throw ArgumentError('Unbound work capture item.');
    }
  }
  final CaptureCandidateWorkEvidence command;
  final CapturePinnedWorkEvidence item;
  final DateTime observedAt;
  WorkCandidatePartition get partition => command.expected.work.partition;
  @override
  String toString() => 'WorkCaptureObservationRequest(redacted)';
}

final class WorkCaptureObservationResponse {
  const WorkCaptureObservationResponse({required this.request, required this.evidence});
  final WorkCaptureObservationRequest request;
  final PinnedWorkEvidence evidence;
  @override
  String toString() => 'WorkCaptureObservationResponse(redacted)';
}

/// Read-only cooperative signal, not forced cancellation.
final class WorkCaptureCancellation {
  WorkCaptureCancellation._();
  final _cancelled = Completer<void>();
  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  static (WorkCaptureCancellation, void Function()) create() {
    final signal = WorkCaptureCancellation._();
    return (signal, () {
      if (!signal._cancelled.isCompleted) signal._cancelled.complete();
    });
  }
}

/// Internal fabricated source port. No HTTP, DB, token or real adapter.
abstract interface class SyntheticWorkObservationSource {
  Future<Result<WorkCaptureObservationResponse>> observe(
    WorkCaptureObservationRequest request, WorkCaptureCancellation cancellation,
  );
}

/// The closed catalog is intentionally independent of other feature stores.
/// Its values are invented, including times sampled for this rehearsal.
abstract final class WorkFixtureCatalog {
  static PinnedWorkEvidence evidence(WorkCaptureObservationRequest request) {
    final p = request.partition;
    if (p.binding != WorkCandidatePartition.fixtureBinding) {
      throw ArgumentError('Foreign work fixture catalog.');
    }
    final id = request.item.evidenceId;
    final at = request.observedAt;
    final window = WorkObservationWindow(from: at, through: at);
    final vehicle = WorkFixtureVehicleId('fixture-vehicle-a');
    final gps = WorkFixtureGpsId('fixture-gps-a');
    final otherGps = WorkFixtureGpsId('fixture-gps-b');
    final selection = request.item.selection;
    switch (selection) {
      case WorkFixtureSelection.vehicleA:
      case WorkFixtureSelection.vehicleB:
        return VehicleWorkEvidence(partition: p, evidenceId: id, capturedAt: at,
          generationId: 'fixture-vehicle-generation', window: window,
          vehicle: selection == WorkFixtureSelection.vehicleA
              ? vehicle : WorkFixtureVehicleId('fixture-vehicle-b'),
          coverage: WorkEvidenceCoverage.fixtureObserved);
      case WorkFixtureSelection.gpsA:
      case WorkFixtureSelection.gpsB:
        return GpsWorkEvidence(partition: p, evidenceId: id, capturedAt: at,
          generationId: 'fixture-gps-generation', window: window,
          gps: selection == WorkFixtureSelection.gpsA ? gps : otherGps);
      case WorkFixtureSelection.attach:
      case WorkFixtureSelection.detach:
      case WorkFixtureSelection.replacement:
      case WorkFixtureSelection.odometerSync:
        final note = switch (selection) {
          WorkFixtureSelection.attach => WorkAssignmentNote.attach,
          WorkFixtureSelection.detach => WorkAssignmentNote.detach,
          WorkFixtureSelection.replacement => WorkAssignmentNote.replacement,
          WorkFixtureSelection.odometerSync => WorkAssignmentNote.odometerSync,
          _ => throw StateError('Unexpected fixture assignment selection.'),
        };
        return AssignmentWorkEvidence(partition: p, evidenceId: id, capturedAt: at,
          generationId: 'fixture-vehicle-generation', window: window,
          vehicle: vehicle, gpsGenerationId: 'fixture-gps-generation',
          gpsWindow: WorkObservationWindow(from: at, through: at), note: note,
          expectedGps: note == WorkAssignmentNote.attach ? null : gps,
          proposedGps: note == WorkAssignmentNote.attach ||
              note == WorkAssignmentNote.replacement ? otherGps : null);
      case WorkFixtureSelection.hourmeter:
      case WorkFixtureSelection.odometer:
        final hour = selection == WorkFixtureSelection.hourmeter;
        return MeterWorkEvidence(partition: p, evidenceId: id, capturedAt: at,
          generationId: 'fixture-meter-generation', window: window, vehicle: vehicle,
          meter: hour ? WorkMeterKind.hourmeter : WorkMeterKind.odometer,
          value: _meterValue(hour), measuredAt: at, expectedGps: gps);
      case WorkFixtureSelection.fuelDraft:
        return FuelDraftWorkEvidence(partition: p, evidenceId: id, capturedAt: at,
          generationId: 'fixture-fuel-generation', window: window, vehicle: vehicle,
          calibrationId: 'fixture-calibration-a', draftId: 'fixture-fuel-draft-a',
          revisionId: 'fixture-fuel-revision-a');
      case WorkFixtureSelection.bast:
        return BastWorkEvidence(partition: p, evidenceId: id, capturedAt: at,
          generationId: 'fixture-bast-generation', window: window,
          bastId: 'fixture-bast-a', revisionId: 'fixture-bast-revision-a');
    }
  }

  static num _meterValue(bool hour) {
    if (hour) return 12.25;
    return 9007199254740993;
  }

  /// Strict semantic readback of all variant fields; numeric tag is retained.
  static bool matches(WorkCaptureObservationRequest request, PinnedWorkEvidence actual) {
    final expected = evidence(request);
    if (actual.partition != expected.partition ||
        actual.evidenceId != expected.evidenceId ||
        actual.capturedAt != expected.capturedAt ||
        actual.kind != expected.kind || actual.coverage != expected.coverage ||
        actual.generationId != expected.generationId ||
        actual.window.from != expected.window.from ||
        actual.window.through != expected.window.through) {
      return false;
    }
    return switch ((expected, actual)) {
      (VehicleWorkEvidence a, VehicleWorkEvidence b) => a.vehicle.value == b.vehicle.value,
      (GpsWorkEvidence a, GpsWorkEvidence b) => a.gps.value == b.gps.value,
      (AssignmentWorkEvidence a, AssignmentWorkEvidence b) =>
        a.vehicle.value == b.vehicle.value &&
        a.gpsGenerationId == b.gpsGenerationId &&
        a.gpsWindow.from == b.gpsWindow.from &&
        a.gpsWindow.through == b.gpsWindow.through && a.note == b.note &&
        a.expectedGps?.value == b.expectedGps?.value &&
        a.proposedGps?.value == b.proposedGps?.value,
      (MeterWorkEvidence a, MeterWorkEvidence b) =>
        a.vehicle.value == b.vehicle.value && a.meter == b.meter &&
        (a.value is int) == (b.value is int) && a.value == b.value &&
        a.measuredAt == b.measuredAt && a.expectedGps?.value == b.expectedGps?.value,
      (FuelDraftWorkEvidence a, FuelDraftWorkEvidence b) =>
        a.vehicle.value == b.vehicle.value && a.calibrationId == b.calibrationId &&
        a.draftId == b.draftId && a.revisionId == b.revisionId,
      (BastWorkEvidence a, BastWorkEvidence b) =>
        a.bastId == b.bastId && a.revisionId == b.revisionId,
      _ => false,
    };
  }
}

final class FixedSyntheticWorkObservationSource implements SyntheticWorkObservationSource {
  const FixedSyntheticWorkObservationSource();

  @override
  Future<Result<WorkCaptureObservationResponse>> observe(
    WorkCaptureObservationRequest request, WorkCaptureCancellation cancellation,
  ) async {
    if (cancellation.isCancelled) return const Result.error(CancelledFailure());
    if (request.partition.binding != WorkCandidatePartition.fixtureBinding) {
      return const Result.error(AuthorizationFailure());
    }
    return Result.ok(WorkCaptureObservationResponse(request: request,
      evidence: WorkFixtureCatalog.evidence(request)));
  }
}
