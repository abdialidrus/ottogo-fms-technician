import 'work_candidate_evidence.dart';
import 'work_candidate_identity.dart';
import 'work_candidate_payload.dart';

enum CandidateWorkState { draft, completedLocally }
enum WorkCompletionIssue {
  missingVehicle, missingGps, incompleteDocumentation, checklistPolicyMismatch,
  pendingMeasurement, missingCalibrationEvidence, unreviewedEvidence,
}

/// Fixed fabricated rules, not installation SOP or permission.
final class SyntheticWorkCompletionPolicy {
  const SyntheticWorkCompletionPolicy();
  static const version = 'fixture-work-completion-v1';
  static const checklistVersion = 'fixture-installation-v1';
  static const requiredChecklist = ['identity', 'placement', 'connections'];

  List<WorkCompletionIssue> issues(CandidateWorkRevision draft,
      {required bool unverifiedEvidenceReviewed}) {
    final issues = <WorkCompletionIssue>[];
    final evidence = draft.evidence.values;
    final vehicle = evidence.any((e) => e is VehicleWorkEvidence ||
        e is ManualWorkEvidence && e.namespace == WorkManualNamespace.vehicleLabel ||
        e is MeterWorkEvidence || e is FuelDraftWorkEvidence ||
        e is AssignmentWorkEvidence);
    final gps = evidence.any((e) => e is GpsWorkEvidence ||
        e is ManualWorkEvidence && e.namespace == WorkManualNamespace.gpsLabel ||
        e is AssignmentWorkEvidence &&
            (e.expectedGps != null || e.proposedGps != null));
    if (!vehicle) issues.add(WorkCompletionIssue.missingVehicle);
    if (draft.payload.kind != CandidateWorkKind.calibration && !gps) {
      issues.add(WorkCompletionIssue.missingGps);
    }
    // All evidence is fabricated; even fixtureObserved is not authoritative.
    if (evidence.isNotEmpty && !unverifiedEvidenceReviewed) {
      issues.add(WorkCompletionIssue.unreviewedEvidence);
    }
    switch (draft.payload) {
      case InstallationWorkPayload p:
        if (p.placement.trim().isEmpty || p.connections.trim().isEmpty ||
            p.notes.trim().isEmpty) {
          issues.add(WorkCompletionIssue.incompleteDocumentation);
        }
        if (p.checklistVersion != checklistVersion ||
            p.checklist.length != requiredChecklist.length ||
            requiredChecklist.any((key) => !p.checklist.any((e) =>
                e.key == key && e.answer != WorkChecklistAnswer.incomplete))) {
          issues.add(WorkCompletionIssue.checklistPolicyMismatch);
        }
      case MaintenanceWorkPayload p:
        if (p.category == null || p.condition.trim().isEmpty ||
            p.actions.trim().isEmpty || p.result.trim().isEmpty) {
          issues.add(WorkCompletionIssue.incompleteDocumentation);
        }
      case CalibrationWorkPayload p:
        if (p.notes.trim().isEmpty) {
          issues.add(WorkCompletionIssue.incompleteDocumentation);
        }
        if (p.hasPendingInput) issues.add(WorkCompletionIssue.pendingMeasurement);
        if (!evidence.any((e) => e is MeterWorkEvidence || e is FuelDraftWorkEvidence)) {
          issues.add(WorkCompletionIssue.missingCalibrationEvidence);
        }
    }
    return List.unmodifiable(issues);
  }
}

/// New evidence can be appended, never retargeted or erased. Revision payloads
/// may change; all earlier payloads and evidence remain pinned in history.
final class CandidateWorkRevision {
  CandidateWorkRevision._({
    required this.identity, required this.predecessor, required this.ordinal,
    required this.recordedAt, required this.payload,
    required Map<String, WorkEvidence> evidence, required this.completion,
    required this.logicalBytes,
  }) : evidence = Map.unmodifiable(evidence);

  final CandidateWorkRevisionId identity;
  final CandidateWorkRevisionId? predecessor;
  final int ordinal;
  final DateTime recordedAt;
  final CandidateWorkPayload payload;
  final Map<String, WorkEvidence> evidence;
  final WorkLocalCompletion? completion;
  final int logicalBytes;
  CandidateWorkState get state => completion == null
      ? CandidateWorkState.draft : CandidateWorkState.completedLocally;
  @override
  String toString() => 'CandidateWorkRevision(redacted)';
}

final class WorkLocalCompletion {
  const WorkLocalCompletion._(this.reviewedDraft, this.completedAt);
  final CandidateWorkRevisionId reviewedDraft;
  final DateTime completedAt;
  String get policyVersion => SyntheticWorkCompletionPolicy.version;
  bool get unverifiedEvidenceReviewed => true;
  @override
  String toString() => 'WorkLocalCompletion(redacted)';
}

sealed class CandidateWorkChange {
  CandidateWorkChange({required this.expected, required this.next,
    required DateTime recordedAt})
    : recordedAt = WorkCandidateLimits.utc(recordedAt) {
    if (expected.work != next.work || expected == next) {
      throw ArgumentError('Invalid work revision transition.');
    }
  }

  final CandidateWorkRevisionId expected, next;
  final DateTime recordedAt;
}

final class SaveCandidateWork extends CandidateWorkChange {
  SaveCandidateWork({required super.expected, required super.next,
    required super.recordedAt, required this.payload,
    required Iterable<WorkEvidence> appendEvidence})
    : appendEvidence = List.unmodifiable(
        appendEvidence.take(WorkCandidateLimits.maxEvidence + 1)) {
    if (this.appendEvidence.length > WorkCandidateLimits.maxEvidence) {
      throw ArgumentError('Work evidence budget exceeded.');
    }
  }
  final CandidateWorkPayload payload;
  final List<WorkEvidence> appendEvidence;
}

final class CompleteCandidateWork extends CandidateWorkChange {
  CompleteCandidateWork({required super.expected, required super.next,
    required super.recordedAt, required this.policy,
    required this.unverifiedEvidenceReviewed});
  final SyntheticWorkCompletionPolicy policy;
  final bool unverifiedEvidenceReviewed;
}

final class CandidateWorkHistory {
  factory CandidateWorkHistory.start({
    required CandidateWorkRevisionId initial, required DateTime recordedAt,
    required CandidateWorkPayload payload, required Iterable<WorkEvidence> evidence,
  }) {
    final at = WorkCandidateLimits.utc(recordedAt);
    final rows = _append(initial.work, payload.kind, at, {}, evidence);
    final revision = _revision(initial, null, 0, at, payload, rows, null);
    return CandidateWorkHistory._(List.unmodifiable([revision]), revision.logicalBytes);
  }

  factory CandidateWorkHistory.replay({
    required CandidateWorkRevisionId initial, required DateTime recordedAt,
    required CandidateWorkPayload payload, required Iterable<WorkEvidence> evidence,
    required Iterable<CandidateWorkChange> changes,
  }) {
    var history = CandidateWorkHistory.start(initial: initial, recordedAt: recordedAt,
      payload: payload, evidence: evidence);
    for (final change in changes) {
      history = history.apply(change);
    }
    return history;
  }

  const CandidateWorkHistory._(this.revisions, this.logicalBytes);
  final List<CandidateWorkRevision> revisions;
  final int logicalBytes;
  CandidateWorkRevision get current => revisions.last;
  CandidateWorkId get identity => current.identity.work;

  CandidateWorkHistory apply(CandidateWorkChange change) {
    if (current.state != CandidateWorkState.draft ||
        change.expected != current.identity || change.next.work != identity ||
        revisions.any((r) => r.identity == change.next) ||
        revisions.length >= WorkCandidateLimits.maxRevisions ||
        change.recordedAt.isBefore(current.recordedAt)) {
      throw ArgumentError('Stale, terminal, reused or exhausted work revision.');
    }
    final CandidateWorkRevision next;
    switch (change) {
      case SaveCandidateWork c:
        if (c.payload.kind != current.payload.kind) {
          throw ArgumentError('Work kind cannot change.');
        }
        // Align the domain transition with capture staging and relational
        // replay: newly introduced evidence cannot predate its reviewed draft.
        // Older retained evidence and earlier observation windows are unchanged.
        if (c.appendEvidence.any((e) => e.capturedAt.isBefore(current.recordedAt))) {
          throw ArgumentError('New work evidence predates the prior revision.');
        }
        next = _revision(c.next, c.expected, revisions.length, c.recordedAt,
          c.payload, _append(identity, c.payload.kind, c.recordedAt,
            current.evidence, c.appendEvidence), null);
      case CompleteCandidateWork c:
        if (c.policy.issues(current,
            unverifiedEvidenceReviewed: c.unverifiedEvidenceReviewed).isNotEmpty ||
            !c.unverifiedEvidenceReviewed) {
          throw ArgumentError('Local completion policy not satisfied.');
        }
        next = _revision(c.next, c.expected, revisions.length, c.recordedAt,
          current.payload, current.evidence,
          WorkLocalCompletion._(c.expected, c.recordedAt));
    }
    if (logicalBytes + next.logicalBytes > WorkCandidateLimits.maxHistoryBytes) {
      throw ArgumentError('Work history budget exceeded.');
    }
    return CandidateWorkHistory._(
      List.unmodifiable([...revisions, next]), logicalBytes + next.logicalBytes);
  }

  static Map<String, WorkEvidence> _append(CandidateWorkId work,
      CandidateWorkKind kind, DateTime at, Map<String, WorkEvidence> previous,
      Iterable<WorkEvidence> additions) {
    final rows = Map<String, WorkEvidence>.of(previous);
    for (final e in additions) {
      if (rows.length >= WorkCandidateLimits.maxEvidence ||
          rows.containsKey(e.evidenceId) || e.partition != work.partition ||
          e.capturedAt.isAfter(at) ||
          (kind != CandidateWorkKind.installation &&
            (e is BastWorkEvidence || e is ManualWorkEvidence &&
              e.namespace == WorkManualNamespace.bastLabel))) {
        throw ArgumentError('Invalid work evidence binding or budget.');
      }
      rows[e.evidenceId] = e;
    }
    final keys = rows.keys.toList()..sort();
    return {for (final key in keys) key: rows[key]!};
  }

  static CandidateWorkRevision _revision(CandidateWorkRevisionId id,
      CandidateWorkRevisionId? previous, int ordinal, DateTime at,
      CandidateWorkPayload payload, Map<String, WorkEvidence> evidence,
      WorkLocalCompletion? completion) {
    final bytes = WorkCandidateLimits.measure(
      [id.work.value, id.value, previous?.value ?? ''], allowance: 512) +
      payload.logicalBytes + evidence.values.fold<int>(0, (sum, e) => sum + e.logicalBytes);
    if (bytes > WorkCandidateLimits.maxHistoryBytes) {
      throw ArgumentError('Work revision budget exceeded.');
    }
    return CandidateWorkRevision._(identity: id, predecessor: previous,
      ordinal: ordinal, recordedAt: at, payload: payload, evidence: evidence,
      completion: completion, logicalBytes: bytes);
  }

  @override
  String toString() => 'CandidateWorkHistory(redacted)';
}
