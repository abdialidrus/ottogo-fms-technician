import 'outbox_candidate_identity.dart';

enum OutboxAssignmentKnowledge { unknown, observedAbsent, observedAssigned }

/// Observation is not a server precondition, grant or eligibility.
final class OutboxAssignmentBaseline {
  const OutboxAssignmentBaseline.unknown() : knowledge = OutboxAssignmentKnowledge.unknown, gps = null;
  const OutboxAssignmentBaseline.absent() : knowledge = OutboxAssignmentKnowledge.observedAbsent, gps = null;
  const OutboxAssignmentBaseline.assigned(OutboxGpsId device)
    : knowledge = OutboxAssignmentKnowledge.observedAssigned, gps = device;
  final OutboxAssignmentKnowledge knowledge;
  final OutboxGpsId? gps;
}

final class OutboxObservationWindow {
  OutboxObservationWindow({required DateTime from, required DateTime through})
    : from = OutboxCandidateLimits.utc(from), through = OutboxCandidateLimits.utc(through) {
    if (through.isBefore(from)) throw ArgumentError('Invalid outbox observation window.');
  }
  final DateTime from, through;
}

enum OutboxMeterSource { fixtureManual, fixtureDevice }

/// Nullable observed values are unknown, not zero. The source enum is a
/// fabricated local label and must never be mapped to a backend enum by name.
final class OutboxMeterBaseline {
  OutboxMeterBaseline({num? hourMeter, num? odometerBaseKm, num? hourMeterBase,
    num? currentOdometerKm, num? deviceDistanceBaseKm, this.source})
    : hourMeter = _number(hourMeter), odometerBaseKm = _number(odometerBaseKm),
      hourMeterBase = _number(hourMeterBase), currentOdometerKm = _number(currentOdometerKm),
      deviceDistanceBaseKm = _number(deviceDistanceBaseKm);
  static num? _number(num? value) => value == null ? null : OutboxCandidateLimits.measurement(value);
  final num? hourMeter, odometerBaseKm, hourMeterBase, currentOdometerKm, deviceDistanceBaseKm;
  final OutboxMeterSource? source;
}

/// Exact scalar/tag comparisons for independent semantic readback. Internal
/// typed values only, not JSON, a wire digest, or cryptographic provenance.
bool outboxScalarEquals(Object? a, Object? b) {
  if (a is num || b is num) {
    return a is num && b is num && (a is int) == (b is int) && a == b;
  }
  return a == b;
}

bool outboxFieldsEqual(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!outboxScalarEquals(a[i], b[i])) return false;
  }
  return true;
}

sealed class OutboxSourceObservation {
  OutboxSourceObservation({required this.partition, required this.id,
    required String generationId, required this.window, required DateTime capturedAt})
    : generationId = OutboxCandidateLimits.id(generationId),
      capturedAt = OutboxCandidateLimits.utc(capturedAt) {
    if (window.through.isAfter(capturedAt)) {
      throw ArgumentError('Observation after outbox source capture.');
    }
  }
  final OutboxCandidatePartition partition;
  final OutboxSourceId id;
  final String generationId;
  final OutboxObservationWindow window;
  final DateTime capturedAt;
  bool get operationallyVerified => false;
  List<Object?> get fields => [partition, id, generationId, window.from, window.through, capturedAt];
  int get logicalBytes => OutboxCandidateLimits.bytes([id.value, generationId], allowance: 128);
  bool matches(OutboxSourceObservation other) =>
      runtimeType == other.runtimeType && outboxFieldsEqual(fields, other.fields);
  @override
  String toString() => 'OutboxSourceObservation(redacted)';
}

final class OutboxVehicleObservation extends OutboxSourceObservation {
  OutboxVehicleObservation({required super.partition, required super.id,
    required super.generationId, required super.window, required super.capturedAt,
    required this.vehicle, required this.assignment, required this.meter,
    required this.active});
  final OutboxVehicleId vehicle;
  final OutboxAssignmentBaseline assignment;
  final OutboxMeterBaseline meter;
  final bool active;
  @override
  List<Object?> get fields => [...super.fields, vehicle, assignment.knowledge, assignment.gps,
    meter.hourMeter, meter.odometerBaseKm, meter.hourMeterBase, meter.currentOdometerKm,
    meter.deviceDistanceBaseKm, meter.source, active];
  @override
  int get logicalBytes => super.logicalBytes + OutboxCandidateLimits.bytes(
    [vehicle.value, assignment.gps?.value ?? ''], allowance: 80);
}

/// Independent GPS observation, never inferred from vehicle observation.
final class OutboxGpsObservation extends OutboxSourceObservation {
  OutboxGpsObservation({required super.partition, required super.id,
    required super.generationId, required super.window, required super.capturedAt,
    required this.gps, required this.active});
  final OutboxGpsId gps;
  final bool active;
  bool get eligibilityVerified => false;
  @override
  List<Object?> get fields => [...super.fields, gps, active];
  @override
  int get logicalBytes => super.logicalBytes + OutboxCandidateLimits.bytes([gps.value], allowance: 16);
}

final class OutboxFuelMeasurement {
  OutboxFuelMeasurement({required num mv, required num liters})
    : mv = OutboxCandidateLimits.measurement(mv), liters = OutboxCandidateLimits.measurement(liters);
  final num mv, liters;
}

/// An immutable selected local edit. Correction pins its original point
/// and exact observed baseline, not merely an ID or matching new values.
final class OutboxFuelEdit {
  OutboxFuelEdit.append({required this.id, required this.measurement})
    : point = null, original = null;
  OutboxFuelEdit.correction({required this.id, required this.measurement,
    required OutboxPointId target, required OutboxFuelMeasurement baseline,
    required bool observedActive})
    : point = target, original = baseline {
    if (!observedActive) throw ArgumentError('Inactive fixture correction target.');
  }
  final OutboxFuelEditId id;
  final OutboxFuelMeasurement measurement;
  final OutboxPointId? point;
  final OutboxFuelMeasurement? original;
  List<Object?> get fields => [id, point, measurement.mv, measurement.liters,
    original?.mv, original?.liters];
  int get logicalBytes => OutboxCandidateLimits.bytes([id.value, point?.value ?? ''], allowance: 80);
}

/// Fabricated exact draft revision, not a M10.6 receipt or point coverage proof.
final class OutboxFuelObservation extends OutboxSourceObservation {
  OutboxFuelObservation({required super.partition, required super.id,
    required super.generationId, required super.window, required super.capturedAt,
    required this.vehicle, required this.calibration, required String draftId,
    required String revisionId, required this.active, required this.vehicleActive,
    required num? tankCapacityL, required Iterable<OutboxFuelEdit> edits})
    : draftId = OutboxCandidateLimits.id(draftId),
      revisionId = OutboxCandidateLimits.id(revisionId),
      tankCapacityL = tankCapacityL == null ? null : OutboxCandidateLimits.measurement(tankCapacityL),
      edits = _edits(edits);
  final OutboxVehicleId vehicle;
  final OutboxCalibrationId calibration;
  final String draftId, revisionId;
  final bool active, vehicleActive;
  final num? tankCapacityL;
  final Map<OutboxFuelEditId, OutboxFuelEdit> edits;
  bool get coverageVerified => false;
  static Map<OutboxFuelEditId, OutboxFuelEdit> _edits(Iterable<OutboxFuelEdit> input) {
    final rows = <OutboxFuelEditId, OutboxFuelEdit>{};
    final points = <OutboxPointId>{};
    for (final edit in input) {
      if (rows.length >= OutboxCandidateLimits.maxFuelEdits ||
          rows.containsKey(edit.id) || (edit.point != null && !points.add(edit.point!))) {
        throw ArgumentError('Invalid outbox fuel edit identity or count.');
      }
      rows[edit.id] = edit;
    }
    final keys = rows.keys.toList()..sort((a, b) => a.value.compareTo(b.value));
    return Map.unmodifiable({for (final key in keys) key: rows[key]!});
  }
  @override
  List<Object?> get fields => [...super.fields, vehicle, calibration, draftId, revisionId,
    active, vehicleActive, tankCapacityL, edits.length, for (final edit in edits.values) ...edit.fields];
  @override
  int get logicalBytes => super.logicalBytes + OutboxCandidateLimits.bytes(
    [vehicle.value, calibration.value, draftId, revisionId], allowance: 32) +
    edits.values.fold<int>(0, (sum, e) => sum + e.logicalBytes);
}

/// Fabricated terminal anchor only; no authority, no link to M10.7 DB.
final class OutboxTerminalAnchor {
  OutboxTerminalAnchor({required this.identity, required String reviewedRevisionId,
    required this.ordinal, required DateTime completedAt,
    required Iterable<OutboxSourceObservation> sources})
    : reviewedRevisionId = OutboxCandidateLimits.id(reviewedRevisionId),
      completedAt = OutboxCandidateLimits.utc(completedAt),
      sources = _sources(identity, completedAt, sources) {
    if (reviewedRevisionId == identity.revisionId || ordinal < 1 || ordinal > 255) {
      throw ArgumentError('Invalid outbox terminal marker.');
    }
  }
  static const policyVersion = 'fixture-outbox-anchor-v1';
  final OutboxTerminalId identity;
  final String reviewedRevisionId;
  final int ordinal;
  final DateTime completedAt;
  final Map<OutboxSourceId, OutboxSourceObservation> sources;
  static Map<OutboxSourceId, OutboxSourceObservation> _sources(OutboxTerminalId id,
      DateTime completedAt, Iterable<OutboxSourceObservation> input) {
    final rows = <OutboxSourceId, OutboxSourceObservation>{};
    for (final source in input) {
      if (rows.length >= OutboxCandidateLimits.maxSourcesPerAnchor ||
          source.partition != id.work.partition || source.capturedAt.isAfter(completedAt) ||
          rows.containsKey(source.id)) {
        throw ArgumentError('Invalid outbox anchor source.');
      }
      rows[source.id] = source;
    }
    final keys = rows.keys.toList()..sort((a, b) => a.value.compareTo(b.value));
    return Map.unmodifiable({for (final key in keys) key: rows[key]!});
  }
  bool contains(OutboxSourceObservation source) => sources[source.id]?.matches(source) ?? false;
  bool matches(OutboxTerminalAnchor other) => identity == other.identity &&
      reviewedRevisionId == other.reviewedRevisionId && ordinal == other.ordinal &&
      completedAt == other.completedAt && sources.length == other.sources.length &&
      sources.values.every(other.contains);
  int get logicalBytes => OutboxCandidateLimits.bytes(
    [identity.work.value, identity.revisionId, identity.markerId, reviewedRevisionId], allowance: 128) +
    sources.values.fold<int>(0, (sum, source) => sum + source.logicalBytes);
  @override
  String toString() => 'OutboxTerminalAnchor(redacted)';
}
