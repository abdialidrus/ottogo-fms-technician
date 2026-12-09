import '../domain/work_candidate_evidence.dart';
import '../domain/work_candidate_history.dart';
import '../domain/work_candidate_identity.dart';
import '../domain/work_candidate_payload.dart';

/// Relational encoding for the isolated candidate only. No JSON or wire DTO.
abstract final class WorkFixtureCodec {
  static Never invalid() => throw const FormatException('Invalid work fixture storage.');

  static T requiredValue<T extends Object>(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value is! T) invalid();
    return value;
  }

  static T? optional<T extends Object>(Map<String, Object?> row, String key) {
    if (!row.containsKey(key)) invalid();
    final value = row[key];
    if (value == null) return null;
    if (value is! T) invalid();
    return value;
  }

  static T enumValue<T extends Enum>(List<T> values, String value) {
    for (final entry in values) {
      if (entry.name == value) return entry;
    }
    invalid();
  }

  static DateTime time(Map<String, Object?> row, String key) {
    final value = requiredValue<int>(row, key);
    if (value < -8640000000000000000 || value > 8640000000000000000) invalid();
    final result = DateTime.fromMicrosecondsSinceEpoch(value, isUtc: true);
    if (result.microsecondsSinceEpoch != value) invalid();
    return result;
  }

  static double binary64(num value) {
    final result = value.toDouble();
    if (!result.isFinite ||
        (value is int && BigInt.from(result) != BigInt.from(value))) invalid();
    return result;
  }

  /// Exact scalar comparison; REAL affinity may return an exactly convertible
  /// int. The independent meter tag must still match.
  static void compare(Map<String, Object?> expected, Map<String, Object?> actual) {
    for (final entry in expected.entries) {
      if (!actual.containsKey(entry.key)) invalid();
      final v = actual[entry.key];
      final e = entry.value;
      if (e is double) {
        if (v is! num || binary64(v) != e) invalid();
      } else if (e is int) {
        if (v is! int || v != e) invalid();
      } else if (v != e) {
        invalid();
      }
    }
  }

  static Map<String, Object?> revision(CandidateWorkRevision r) => {
    'revision_id': r.identity.value, 'kind': r.payload.kind.name,
    'ordinal': r.ordinal, 'state': r.state.name,
    'recorded_at_us': r.recordedAt.microsecondsSinceEpoch,
    'previous_revision_id': r.predecessor?.value,
    'previous_ordinal': r.ordinal == 0 ? null : r.ordinal - 1,
    'previous_state': r.ordinal == 0 ? null : 'draft',
    'checklist_count': checklist(r.payload).length,
    'evidence_count': r.evidence.length, 'logical_bytes': r.logicalBytes,
  };

  static List<WorkChecklistEntry> checklist(CandidateWorkPayload p) =>
      p is InstallationWorkPayload ? p.checklist : const [];

  static Map<String, Object?> checklistRow(WorkChecklistEntry e, int position) => {
    'kind': 'installation', 'checklist_key': e.key, 'position': position,
    'answer': e.answer.name, 'reason': e.reason,
  };

  static Map<String, Object?> payload(CandidateWorkPayload p) => {
    'kind': p.kind.name,
    'checklist_version': p is InstallationWorkPayload ? p.checklistVersion : null,
    'placement': p is InstallationWorkPayload ? p.placement : null,
    'connections': p is InstallationWorkPayload ? p.connections : null,
    'installation_notes': p is InstallationWorkPayload ? p.notes : null,
    'external_documentation': p is InstallationWorkPayload ? p.externalDocumentation : null,
    'maintenance_category': p is MaintenanceWorkPayload ? p.category?.name : null,
    'condition_notes': p is MaintenanceWorkPayload ? p.condition : null,
    'actions_notes': p is MaintenanceWorkPayload ? p.actions : null,
    'result_notes': p is MaintenanceWorkPayload ? p.result : null,
    'calibration_notes': p is CalibrationWorkPayload ? p.notes : null,
    'pending_volume': p is CalibrationWorkPayload ? p.pendingVolume : null,
    'pending_reading': p is CalibrationWorkPayload ? p.pendingReading : null,
    'pending_capacity': p is CalibrationWorkPayload ? p.pendingCapacity : null,
  };

  static CandidateWorkPayload decodePayload(Map<String, Object?> row,
      List<Map<String, Object?>> rows) {
    String s(String key) => requiredValue<String>(row, key);
    final kind = enumValue(CandidateWorkKind.values, s('kind'));
    final category = optional<String>(row, 'maintenance_category');
    final entries = <WorkChecklistEntry>[];
    if (rows.length > WorkCandidateLimits.maxChecklist ||
        (kind != CandidateWorkKind.installation && rows.isNotEmpty)) invalid();
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final entry = WorkChecklistEntry(key: requiredValue<String>(r, 'checklist_key'),
        answer: enumValue(WorkChecklistAnswer.values, requiredValue<String>(r, 'answer')),
        reason: requiredValue<String>(r, 'reason'));
      compare(checklistRow(entry, i), r);
      if (i > 0 && entries.last.key.compareTo(entry.key) >= 0) invalid();
      entries.add(entry);
    }
    final decoded = switch (kind) {
      CandidateWorkKind.installation => InstallationWorkPayload(
        checklistVersion: s('checklist_version'), checklist: entries,
        placement: s('placement'), connections: s('connections'),
        notes: s('installation_notes'), externalDocumentation: s('external_documentation')),
      CandidateWorkKind.maintenance => MaintenanceWorkPayload(
        category: category == null ? null : enumValue(WorkMaintenanceCategory.values, category),
        condition: s('condition_notes'), actions: s('actions_notes'), result: s('result_notes')),
      CandidateWorkKind.calibration => CalibrationWorkPayload(notes: s('calibration_notes'),
        pendingVolume: s('pending_volume'), pendingReading: s('pending_reading'),
        pendingCapacity: s('pending_capacity')),
    };
    compare(payload(decoded), row);
    return decoded;
  }

  static Map<String, Object?> evidence(WorkEvidence e) {
    final p = e is PinnedWorkEvidence ? e : null;
    final a = e is AssignmentWorkEvidence ? e : null;
    final m = e is MeterWorkEvidence ? e : null;
    final fuel = e is FuelDraftWorkEvidence ? e : null;
    final bast = e is BastWorkEvidence ? e : null;
    return {
      'evidence_id': e.evidenceId, 'captured_at_us': e.capturedAt.microsecondsSinceEpoch,
      'evidence_kind': p?.kind.name ?? 'manual', 'coverage': p?.coverage.name ?? 'unverified',
      'manual_namespace': e is ManualWorkEvidence ? e.namespace.name : null,
      'manual_literal': e is ManualWorkEvidence ? e.literal : null,
      'generation_id': p?.generationId, 'observed_from_us': p?.window.from.microsecondsSinceEpoch,
      'observed_through_us': p?.window.through.microsecondsSinceEpoch,
      'vehicle_id': switch (e) {
        VehicleWorkEvidence v => v.vehicle.value,
        AssignmentWorkEvidence v => v.vehicle.value,
        MeterWorkEvidence v => v.vehicle.value,
        FuelDraftWorkEvidence v => v.vehicle.value,
        _ => null,
      },
      'gps_id': e is GpsWorkEvidence ? e.gps.value : null,
      'gps_generation_id': a?.gpsGenerationId,
      'gps_from_us': a?.gpsWindow.from.microsecondsSinceEpoch,
      'gps_through_us': a?.gpsWindow.through.microsecondsSinceEpoch,
      'assignment_note': a?.note.name,
      'expected_gps_id': a?.expectedGps?.value ?? m?.expectedGps?.value,
      'proposed_gps_id': a?.proposedGps?.value,
      'meter_kind': m?.meter.name,
      'meter_value_kind': m == null ? null : m.value is int ? 'integer' : 'binary64',
      'meter_integer': m != null && m.value is int ? m.value : null,
      'meter_binary64': m != null && m.value is double ? m.value : null,
      'measured_at_us': m?.measuredAt.microsecondsSinceEpoch,
      'calibration_id': fuel?.calibrationId, 'fuel_draft_id': fuel?.draftId,
      'fuel_revision_id': fuel?.revisionId, 'bast_id': bast?.bastId,
      'bast_revision_id': bast?.revisionId,
    };
  }

  static WorkEvidence decodeEvidence(WorkCandidatePartition partition, Map<String, Object?> row) {
    String s(String key) => requiredValue<String>(row, key);
    final id = s('evidence_id'), captured = time(row, 'captured_at_us');
    final kind = s('evidence_kind');
    final WorkEvidence decoded;
    if (kind == 'manual') {
      decoded = ManualWorkEvidence(partition: partition, evidenceId: id,
        capturedAt: captured, namespace: enumValue(WorkManualNamespace.values,
          s('manual_namespace')), literal: s('manual_literal'));
    } else {
      final generation = s('generation_id');
      final window = WorkObservationWindow(from: time(row, 'observed_from_us'),
        through: time(row, 'observed_through_us'));
      WorkFixtureVehicleId vehicle() => WorkFixtureVehicleId(s('vehicle_id'));
      WorkFixtureGpsId? gps(String key) {
        final value = optional<String>(row, key);
        return value == null ? null : WorkFixtureGpsId(value);
      }
      num meterValue() {
        final integer = optional<int>(row, 'meter_integer');
        final real = optional<num>(row, 'meter_binary64');
        if (s('meter_value_kind') == 'integer' && integer != null && real == null) {
          return integer;
        }
        if (s('meter_value_kind') == 'binary64' && integer == null && real != null) {
          return binary64(real);
        }
        invalid();
      }
      decoded = switch (enumValue(WorkEvidenceKind.values, kind)) {
        WorkEvidenceKind.vehicle => VehicleWorkEvidence(partition: partition,
          evidenceId: id, capturedAt: captured, generationId: generation, window: window,
          vehicle: vehicle(), coverage: enumValue(WorkEvidenceCoverage.values, s('coverage'))),
        WorkEvidenceKind.gps => GpsWorkEvidence(partition: partition, evidenceId: id,
          capturedAt: captured, generationId: generation, window: window,
          gps: WorkFixtureGpsId(s('gps_id'))),
        WorkEvidenceKind.assignment => AssignmentWorkEvidence(partition: partition,
          evidenceId: id, capturedAt: captured, generationId: generation, window: window,
          vehicle: vehicle(), gpsGenerationId: s('gps_generation_id'),
          gpsWindow: WorkObservationWindow(from: time(row, 'gps_from_us'),
            through: time(row, 'gps_through_us')),
          note: enumValue(WorkAssignmentNote.values, s('assignment_note')),
          expectedGps: gps('expected_gps_id'), proposedGps: gps('proposed_gps_id')),
        WorkEvidenceKind.meter => MeterWorkEvidence(partition: partition, evidenceId: id,
          capturedAt: captured, generationId: generation, window: window,
          vehicle: vehicle(), meter: enumValue(WorkMeterKind.values, s('meter_kind')),
          value: meterValue(), measuredAt: time(row, 'measured_at_us'),
          expectedGps: gps('expected_gps_id')),
        WorkEvidenceKind.fuelDraft => FuelDraftWorkEvidence(partition: partition,
          evidenceId: id, capturedAt: captured, generationId: generation, window: window,
          vehicle: vehicle(), calibrationId: s('calibration_id'), draftId: s('fuel_draft_id'),
          revisionId: s('fuel_revision_id')),
        WorkEvidenceKind.bast => BastWorkEvidence(partition: partition, evidenceId: id,
          capturedAt: captured, generationId: generation, window: window,
          bastId: s('bast_id'), revisionId: s('bast_revision_id')),
      };
    }
    compare(evidence(decoded), row);
    return decoded;
  }

  /// Fixed local policy evidence, not server acknowledgement or authorization.
  static Map<String, Object?> completion(CandidateWorkRevision revision) {
    final marker = revision.completion;
    if (marker == null || revision.state != CandidateWorkState.completedLocally ||
        revision.ordinal == 0 || revision.predecessor != marker.reviewedDraft ||
        revision.recordedAt != marker.completedAt) invalid();
    return {
      'revision_id': revision.identity.value,
      'reviewed_revision_id': marker.reviewedDraft.value,
      'reviewed_ordinal': revision.ordinal - 1,
      'state': revision.state.name,
      'completed_at_us': marker.completedAt.microsecondsSinceEpoch,
      'policy_version': marker.policyVersion,
      'unverified_reviewed': marker.unverifiedEvidenceReviewed ? 1 : 0,
    };
  }

  static void requirePayloadEquivalent(CandidateWorkPayload a, CandidateWorkPayload b) {
    compare(payload(a), payload(b));
    final ac = checklist(a), bc = checklist(b);
    if (ac.length != bc.length) invalid();
    for (var i = 0; i < ac.length; i++) {
      compare(checklistRow(ac[i], i), checklistRow(bc[i], i));
    }
  }

  static void requireEquivalent(CandidateWorkHistory a, CandidateWorkHistory b) {
    if (a.identity != b.identity || a.logicalBytes != b.logicalBytes ||
        a.revisions.length != b.revisions.length) invalid();
    for (var i = 0; i < a.revisions.length; i++) {
      final x = a.revisions[i], y = b.revisions[i];
      compare(revision(x), revision(y));
      requirePayloadEquivalent(x.payload, y.payload);
      if (x.state == CandidateWorkState.completedLocally) {
        compare(completion(x), completion(y));
      }
      if (x.evidence.length != y.evidence.length) invalid();
      for (final entry in x.evidence.entries) {
        final other = y.evidence[entry.key];
        if (other == null || entry.value.partition != other.partition) invalid();
        compare(evidence(entry.value), evidence(other));
      }
    }
  }
}
