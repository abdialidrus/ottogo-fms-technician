import 'work_candidate_identity.dart';

enum WorkEvidenceKind { vehicle, gps, assignment, meter, fuelDraft, bast }
enum WorkEvidenceCoverage { unverified, fixtureObserved }
enum WorkManualNamespace { vehicleLabel, gpsLabel, bastLabel }
enum WorkMeterKind { hourmeter, odometer }
enum WorkAssignmentNote { attach, detach, replacement, odometerSync }

/// A fabricated local observation; never authenticates a real target.
sealed class WorkEvidence {
  WorkEvidence({required this.partition, required String evidenceId,
    required DateTime capturedAt})
    : evidenceId = WorkCandidateLimits.id(evidenceId),
      capturedAt = WorkCandidateLimits.utc(capturedAt);

  final WorkCandidatePartition partition;
  final String evidenceId;
  final DateTime capturedAt;
  int get logicalBytes;
  @override
  String toString() => 'WorkEvidence(redacted)';
}

final class ManualWorkEvidence extends WorkEvidence {
  ManualWorkEvidence({required super.partition, required super.evidenceId,
    required super.capturedAt, required this.namespace, required String literal})
    : literal = WorkCandidateLimits.text(literal) {
    if (literal.trim().isEmpty) throw ArgumentError('Empty manual evidence.');
  }

  final WorkManualNamespace namespace;
  final String literal;
  WorkEvidenceCoverage get coverage => WorkEvidenceCoverage.unverified;
  @override
  int get logicalBytes => WorkCandidateLimits.measure(
    [evidenceId, literal], allowance: 64);
}

/// Encoded fixture IDs are separate from manual labels and numeric history IDs.
final class WorkFixtureVehicleId {
  WorkFixtureVehicleId(String value) : value = WorkCandidateLimits.id(value);
  final String value;
}

final class WorkFixtureGpsId {
  WorkFixtureGpsId(String value) : value = WorkCandidateLimits.id(value);
  final String value;
}

final class WorkObservationWindow {
  WorkObservationWindow({required DateTime from, required DateTime through})
    : from = WorkCandidateLimits.utc(from),
      through = WorkCandidateLimits.utc(through) {
    if (through.isBefore(from)) throw ArgumentError('Invalid observation window.');
  }

  final DateTime from, through;
}

/// Independent typed source references; no actual cross-feature integration.
sealed class PinnedWorkEvidence extends WorkEvidence {
  PinnedWorkEvidence({required super.partition, required super.evidenceId,
    required super.capturedAt, required String generationId,
    required this.window})
    : generationId = WorkCandidateLimits.id(generationId) {
    if (window.through.isAfter(capturedAt)) {
      throw ArgumentError('Observation after capture.');
    }
  }

  final String generationId;
  final WorkObservationWindow window;
  WorkEvidenceKind get kind;
  WorkEvidenceCoverage get coverage;
  int get baseBytes => WorkCandidateLimits.measure(
    [evidenceId, generationId], allowance: 128);
}

final class VehicleWorkEvidence extends PinnedWorkEvidence {
  VehicleWorkEvidence({required super.partition, required super.evidenceId,
    required super.capturedAt, required super.generationId,
    required super.window, required this.vehicle, required this.coverage});

  final WorkFixtureVehicleId vehicle;
  @override
  final WorkEvidenceCoverage coverage;
  @override
  WorkEvidenceKind get kind => WorkEvidenceKind.vehicle;
  @override
  int get logicalBytes => baseBytes + WorkCandidateLimits.measure(
    [vehicle.value], allowance: 16);
}

final class GpsWorkEvidence extends PinnedWorkEvidence {
  GpsWorkEvidence({required super.partition, required super.evidenceId,
    required super.capturedAt, required super.generationId,
    required super.window, required this.gps});

  final WorkFixtureGpsId gps;
  @override
  WorkEvidenceCoverage get coverage => WorkEvidenceCoverage.unverified;
  @override
  WorkEvidenceKind get kind => WorkEvidenceKind.gps;
  @override
  int get logicalBytes => baseBytes + WorkCandidateLimits.measure(
    [gps.value], allowance: 16);
}

/// Independent vehicle/GPS observation intervals. Null expected device is
/// unknown, never proof of an unassigned device. No executable intent.
final class AssignmentWorkEvidence extends PinnedWorkEvidence {
  AssignmentWorkEvidence({required super.partition, required super.evidenceId,
    required super.capturedAt, required super.generationId,
    required super.window, required this.vehicle,
    required String gpsGenerationId, required this.gpsWindow,
    required this.note, this.expectedGps, this.proposedGps})
    : gpsGenerationId = WorkCandidateLimits.id(gpsGenerationId) {
    if (gpsWindow.through.isAfter(capturedAt) ||
        (note == WorkAssignmentNote.attach && proposedGps == null) ||
        (note == WorkAssignmentNote.replacement &&
          (expectedGps == null || proposedGps == null ||
           expectedGps?.value == proposedGps?.value)) ||
        ((note == WorkAssignmentNote.detach ||
          note == WorkAssignmentNote.odometerSync) &&
          (expectedGps == null || proposedGps != null))) {
      throw ArgumentError('Invalid assignment documentation.');
    }
  }

  final WorkFixtureVehicleId vehicle;
  final String gpsGenerationId;
  final WorkObservationWindow gpsWindow;
  final WorkAssignmentNote note;
  final WorkFixtureGpsId? expectedGps, proposedGps;
  @override
  WorkEvidenceCoverage get coverage => WorkEvidenceCoverage.unverified;
  @override
  WorkEvidenceKind get kind => WorkEvidenceKind.assignment;
  @override
  int get logicalBytes => baseBytes + WorkCandidateLimits.measure(
    [vehicle.value, gpsGenerationId, expectedGps?.value ?? '',
      proposedGps?.value ?? ''], allowance: 48);
}

/// Observation only. Preserve exact numeric tag, never derive meter anchors.
final class MeterWorkEvidence extends PinnedWorkEvidence {
  MeterWorkEvidence({required super.partition, required super.evidenceId,
    required super.capturedAt, required super.generationId,
    required super.window, required this.vehicle, required this.meter,
    required this.value, required DateTime measuredAt, this.expectedGps})
    : measuredAt = WorkCandidateLimits.utc(measuredAt) {
    if (!value.isFinite || value < 0 || measuredAt.isAfter(capturedAt)) {
      throw ArgumentError('Invalid meter observation.');
    }
  }

  final WorkFixtureVehicleId vehicle;
  final WorkMeterKind meter;
  final num value;
  final DateTime measuredAt;
  final WorkFixtureGpsId? expectedGps;
  @override
  WorkEvidenceCoverage get coverage => WorkEvidenceCoverage.unverified;
  @override
  WorkEvidenceKind get kind => WorkEvidenceKind.meter;
  @override
  int get logicalBytes => baseBytes + WorkCandidateLimits.measure(
    [vehicle.value, expectedGps?.value ?? ''], allowance: 48);
}

/// References an exact fabricated fuel revision; never copies points.
final class FuelDraftWorkEvidence extends PinnedWorkEvidence {
  FuelDraftWorkEvidence({required super.partition, required super.evidenceId,
    required super.capturedAt, required super.generationId,
    required super.window, required this.vehicle,
    required String calibrationId, required String draftId,
    required String revisionId})
    : calibrationId = WorkCandidateLimits.id(calibrationId),
      draftId = WorkCandidateLimits.id(draftId),
      revisionId = WorkCandidateLimits.id(revisionId);

  final WorkFixtureVehicleId vehicle;
  final String calibrationId, draftId, revisionId;
  @override
  WorkEvidenceCoverage get coverage => WorkEvidenceCoverage.unverified;
  @override
  WorkEvidenceKind get kind => WorkEvidenceKind.fuelDraft;
  @override
  int get logicalBytes => baseBytes + WorkCandidateLimits.measure(
    [vehicle.value, calibrationId, draftId, revisionId], allowance: 32);
}

/// Optional existing BAST reference only; no document data or status.
final class BastWorkEvidence extends PinnedWorkEvidence {
  BastWorkEvidence({required super.partition, required super.evidenceId,
    required super.capturedAt, required super.generationId,
    required super.window, required String bastId, required String revisionId})
    : bastId = WorkCandidateLimits.id(bastId),
      revisionId = WorkCandidateLimits.id(revisionId);

  final String bastId, revisionId;
  @override
  WorkEvidenceCoverage get coverage => WorkEvidenceCoverage.unverified;
  @override
  WorkEvidenceKind get kind => WorkEvidenceKind.bast;
  @override
  int get logicalBytes => baseBytes + WorkCandidateLimits.measure(
    [bastId, revisionId], allowance: 32);
}
