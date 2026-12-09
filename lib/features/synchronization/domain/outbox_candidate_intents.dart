import 'outbox_candidate_identity.dart';
import 'outbox_candidate_sources.dart';

enum OutboxOperationKind {
  meterUpdate, hourmeterCalibration, odometerCalibration,
  attachDevice, detachDevice, odometerSync, fuelPointAppend, fuelPointCorrection,
}

/// Conservative resource keys. Vehicle-wide conflicts include fuel and meter;
/// unknown assignment reserves a wildcard GPS resource, never known absence.
enum OutboxResourceKind { vehicle, gps, anyGps, calibration, point }
final class OutboxResource {
  const OutboxResource._(this.kind, this.first, [this.second]);
  factory OutboxResource.vehicle(OutboxVehicleId id) => OutboxResource._(OutboxResourceKind.vehicle, id);
  factory OutboxResource.gps(OutboxGpsId id) => OutboxResource._(OutboxResourceKind.gps, id);
  const OutboxResource.anyGps() : this._(OutboxResourceKind.anyGps, null);
  factory OutboxResource.calibration(OutboxCalibrationId id) =>
      OutboxResource._(OutboxResourceKind.calibration, id);
  factory OutboxResource.point(OutboxCalibrationId calibration, OutboxPointId point) =>
      OutboxResource._(OutboxResourceKind.point, calibration, point);
  final OutboxResourceKind kind;
  final OutboxFixtureId? first, second;
  bool overlaps(OutboxResource other) =>
      this == other ||
      (kind == OutboxResourceKind.anyGps && other.kind == OutboxResourceKind.gps) ||
      (kind == OutboxResourceKind.gps && other.kind == OutboxResourceKind.anyGps);
  @override
  bool operator ==(Object other) => other is OutboxResource &&
      kind == other.kind && first == other.first && second == other.second;
  @override
  int get hashCode => Object.hash(kind, first, second);
  @override
  String toString() => 'OutboxResource(redacted)';
}

sealed class OutboxIntent {
  OutboxIntent({required DateTime recordedAt}) : recordedAt = OutboxCandidateLimits.utc(recordedAt);
  final DateTime recordedAt;
  OutboxOperationKind get kind;
  List<OutboxSourceObservation> get sources;
  Set<OutboxResource> get resources;
  List<Object?> get fields => [kind, recordedAt];
  int get logicalBytes;
  bool get dispatchEnabled => false;
  bool matches(OutboxIntent other) => runtimeType == other.runtimeType &&
      outboxFieldsEqual(fields, other.fields) && sources.length == other.sources.length &&
      List.generate(sources.length, (i) => sources[i].matches(other.sources[i])).every((v) => v);
  void validateSourceTimes() {
    if (sources.any((s) => s.capturedAt.isAfter(recordedAt))) {
      throw ArgumentError('Outbox intent predates observation.');
    }
  }
  @override
  String toString() => 'OutboxIntent(redacted)';
}

sealed class OutboxVehicleIntent extends OutboxIntent {
  OutboxVehicleIntent({required super.recordedAt, required this.observed}) {
    if (!observed.active || observed.capturedAt.isAfter(recordedAt)) {
      throw ArgumentError('Invalid outbox vehicle observation.');
    }
  }
  final OutboxVehicleObservation observed;
  @override
  List<OutboxSourceObservation> get sources => List.unmodifiable([observed]);
  @override
  Set<OutboxResource> get resources => Set.unmodifiable({
    OutboxResource.vehicle(observed.vehicle),
    if (observed.assignment.knowledge == OutboxAssignmentKnowledge.unknown)
      const OutboxResource.anyGps(),
    if (observed.assignment.gps != null) OutboxResource.gps(observed.assignment.gps!),
  });
  @override
  int get logicalBytes => 128 + observed.logicalBytes;
}

final class OutboxMeterUpdate extends OutboxVehicleIntent {
  OutboxMeterUpdate({required super.recordedAt, required super.observed,
    required num hourMeter, required num odometerBaseKm, required num hourMeterBase,
    required num currentOdometerKm, required this.source})
    : hourMeter = OutboxCandidateLimits.measurement(hourMeter),
      odometerBaseKm = OutboxCandidateLimits.measurement(odometerBaseKm),
      hourMeterBase = OutboxCandidateLimits.measurement(hourMeterBase),
      currentOdometerKm = OutboxCandidateLimits.measurement(currentOdometerKm);
  final num hourMeter, odometerBaseKm, hourMeterBase, currentOdometerKm;
  final OutboxMeterSource source;
  @override
  OutboxOperationKind get kind => OutboxOperationKind.meterUpdate;
  @override
  List<Object?> get fields => [...super.fields, hourMeter, odometerBaseKm,
    hourMeterBase, currentOdometerKm, source];
}

sealed class OutboxCalibrationIntent extends OutboxVehicleIntent {
  OutboxCalibrationIntent({required super.recordedAt, required super.observed,
    required num value, required DateTime measuredAt})
    : value = OutboxCandidateLimits.measurement(value),
      measuredAt = OutboxCandidateLimits.utc(measuredAt) {
    if (measuredAt.isAfter(recordedAt)) throw ArgumentError('Future outbox measurement.');
  }
  final num value;
  final DateTime measuredAt;
  @override
  List<Object?> get fields => [...super.fields, value, measuredAt];
}
final class OutboxHourmeterCalibration extends OutboxCalibrationIntent {
  OutboxHourmeterCalibration({required super.recordedAt, required super.observed,
    required super.value, required super.measuredAt});
  @override
  OutboxOperationKind get kind => OutboxOperationKind.hourmeterCalibration;
}
final class OutboxOdometerCalibration extends OutboxCalibrationIntent {
  OutboxOdometerCalibration({required super.recordedAt, required super.observed,
    required super.value, required super.measuredAt});
  @override
  OutboxOperationKind get kind => OutboxOperationKind.odometerCalibration;
}

final class OutboxAttachDevice extends OutboxVehicleIntent {
  OutboxAttachDevice({required super.recordedAt, required super.observed, required this.proposed}) {
    if (proposed.partition != observed.partition || !proposed.active ||
        observed.assignment.knowledge == OutboxAssignmentKnowledge.observedAssigned) {
      throw ArgumentError('Invalid attach documentation; replacement excluded.');
    }
    validateSourceTimes();
  }
  final OutboxGpsObservation proposed;
  @override
  OutboxOperationKind get kind => OutboxOperationKind.attachDevice;
  @override
  List<OutboxSourceObservation> get sources => List.unmodifiable([observed, proposed]);
  @override
  Set<OutboxResource> get resources => Set.unmodifiable({
    ...super.resources, OutboxResource.gps(proposed.gps)});
  @override
  int get logicalBytes => super.logicalBytes + proposed.logicalBytes;
}

sealed class OutboxExpectedDeviceIntent extends OutboxVehicleIntent {
  OutboxExpectedDeviceIntent({required super.recordedAt, required super.observed, required this.expected}) {
    if (expected.partition != observed.partition ||
        observed.assignment.knowledge == OutboxAssignmentKnowledge.observedAbsent ||
        (observed.assignment.gps != null && observed.assignment.gps != expected.gps)) {
      throw ArgumentError('Invalid expected device documentation.');
    }
    validateSourceTimes();
  }
  final OutboxGpsObservation expected;
  @override
  List<OutboxSourceObservation> get sources => List.unmodifiable([observed, expected]);
  @override
  Set<OutboxResource> get resources => Set.unmodifiable({
    ...super.resources, OutboxResource.gps(expected.gps)});
  @override
  int get logicalBytes => super.logicalBytes + expected.logicalBytes;
}
final class OutboxDetachDevice extends OutboxExpectedDeviceIntent {
  OutboxDetachDevice({required super.recordedAt, required super.observed, required super.expected});
  @override
  OutboxOperationKind get kind => OutboxOperationKind.detachDevice;
}
final class OutboxOdometerSync extends OutboxExpectedDeviceIntent {
  OutboxOdometerSync({required super.recordedAt, required super.observed, required super.expected});
  @override
  OutboxOperationKind get kind => OutboxOperationKind.odometerSync;
}

sealed class OutboxFuelIntent extends OutboxIntent {
  OutboxFuelIntent({required super.recordedAt, required this.observed}) {
    if (!observed.active || !observed.vehicleActive || observed.capturedAt.isAfter(recordedAt)) {
      throw ArgumentError('Invalid outbox fuel observation.');
    }
  }
  final OutboxFuelObservation observed;
  @override
  List<OutboxSourceObservation> get sources => List.unmodifiable([observed]);
  @override
  Set<OutboxResource> get resources => Set.unmodifiable({
    OutboxResource.vehicle(observed.vehicle), OutboxResource.calibration(observed.calibration)});
  @override
  int get logicalBytes => 128 + observed.logicalBytes;
}

final class OutboxFuelPointAppend extends OutboxFuelIntent {
  OutboxFuelPointAppend({required super.recordedAt, required super.observed,
    required Iterable<OutboxFuelEditId> selected})
    : selected = _select(observed, selected);
  final List<OutboxFuelEditId> selected;
  static List<OutboxFuelEditId> _select(OutboxFuelObservation source, Iterable<OutboxFuelEditId> input) {
    final ids = <OutboxFuelEditId>{};
    for (final id in input) {
      final edit = source.edits[id];
      if (ids.length >= OutboxCandidateLimits.maxFuelEdits || !ids.add(id) ||
          edit == null || edit.point != null) {
        throw ArgumentError('Invalid outbox fuel append selection.');
      }
    }
    if (ids.isEmpty) throw ArgumentError('Empty outbox fuel append.');
    return List.unmodifiable(ids.toList()..sort((a, b) => a.value.compareTo(b.value)));
  }
  @override
  OutboxOperationKind get kind => OutboxOperationKind.fuelPointAppend;
  @override
  List<Object?> get fields => [...super.fields, selected.length, ...selected];
  @override
  int get logicalBytes => super.logicalBytes + OutboxCandidateLimits.bytes(
    selected.map((id) => id.value), allowance: 32);
}

final class OutboxFuelPointCorrection extends OutboxFuelIntent {
  OutboxFuelPointCorrection({required super.recordedAt, required super.observed,
    required this.selected}) {
    final edit = observed.edits[selected];
    if (edit == null || edit.point == null || edit.original == null) {
      throw ArgumentError('Invalid outbox fuel correction selection.');
    }
  }
  final OutboxFuelEditId selected;
  OutboxPointId get point => observed.edits[selected]!.point!;
  @override
  OutboxOperationKind get kind => OutboxOperationKind.fuelPointCorrection;
  @override
  List<Object?> get fields => [...super.fields, selected];
  @override
  Set<OutboxResource> get resources => Set.unmodifiable({
    ...super.resources, OutboxResource.point(observed.calibration, point)});
  @override
  int get logicalBytes => super.logicalBytes + OutboxCandidateLimits.bytes([selected.value], allowance: 16);
}
