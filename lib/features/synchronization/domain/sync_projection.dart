import '../../../domain/sync_operation.dart';
import '../../../domain/work_repository.dart';
import '../../../domain/work_session.dart';

/// Allowlisted local reasons only. Never expose a raw stored reason string.
/// A known reason must agree with the recorded status.
enum SyncReviewReason {
  interrupted, missingReceipt, outcomeUnknown, notApplied,
  retryLimit, conflict, rejected, unspecified,
}

SyncReviewReason _reviewReason(SyncSnapshot snapshot) =>
    switch ((snapshot.status, snapshot.reasonCode)) {
      (SyncStatus.unknownOutcome, 'interrupted') => SyncReviewReason.interrupted,
      (SyncStatus.unknownOutcome, 'missing_receipt') => SyncReviewReason.missingReceipt,
      (SyncStatus.unknownOutcome, 'outcome_unknown') => SyncReviewReason.outcomeUnknown,
      (SyncStatus.retryScheduled, 'not_applied') => SyncReviewReason.notApplied,
      (SyncStatus.rejected, 'retry_limit') => SyncReviewReason.retryLimit,
      (SyncStatus.conflict, 'conflict') => SyncReviewReason.conflict,
      (SyncStatus.rejected, 'rejected') => SyncReviewReason.rejected,
      _ => SyncReviewReason.unspecified,
    };

enum SyncIntegrityIssue {
  invalidIdentity, duplicateOperation, duplicateSessionOperation,
  missingSession, ambiguousSession, incompleteSession, invalidAttempts,
  missingClaim, missingSchedule, missingReceipt,
}

/// Read-only demo projection. No receipt, payload, attempt token, raw
/// reason code, or dispatch/retry capability.
final class SyncRow {
  const SyncRow({
    required this.status, required this.attempts, required this.scheduledAt,
    required this.session, required this.inconsistent,
    required this.createdAt, required this.reason, required this.issues,
  });
  final SyncStatus status;
  final int? attempts;
  final DateTime? scheduledAt;
  final WorkSession? session;
  final bool inconsistent;
  final DateTime createdAt;
  final SyncReviewReason reason;
  final List<SyncIntegrityIssue> issues;

  bool get needsReconciliation =>
      inconsistent || status == SyncStatus.unknownOutcome;
  bool get mayOpen => session != null && !inconsistent;
  bool get needsAttention => needsReconciliation ||
      status == SyncStatus.blocked || status == SyncStatus.inFlight ||
      status == SyncStatus.retryScheduled || status == SyncStatus.conflict ||
      status == SyncStatus.rejected;
}

final class SyncProjection {
  SyncProjection._(Iterable<SyncRow> rows, Map<SyncStatus, int> counts,
    this.missingOutboxCount)
    : rows = List<SyncRow>.unmodifiable(rows),
      counts = Map<SyncStatus, int>.unmodifiable(counts);

  final List<SyncRow> rows;
  final Map<SyncStatus, int> counts;
  /// Completed local records with no corresponding outbox row. No invented
  /// operation or status; the UI reports the integrity gap separately.
  final int missingOutboxCount;
  bool get dispatchEnabled => false;
  int get reconciliationCount =>
      rows.where((row) => row.needsReconciliation).length;

  int get attentionCount => rows.where((row) => row.needsAttention).length;

  List<SyncRow> filtered(SyncStatus? status, {bool attentionOnly = false}) =>
      List<SyncRow>.unmodifiable(rows.where((row) =>
        (status == null || row.status == status) &&
        (!attentionOnly || row.needsAttention),
      ));
}

/// Counts are recorded local statuses, never authoritative server state.
/// The single-operation/session assumption applies only to the demo schema.
SyncProjection projectDemoSync({
  required Iterable<PendingOperation> operations,
  required Iterable<WorkSession> sessions,
}) {
  final bySession = <String, List<WorkSession>>{};
  for (final session in sessions) {
    (bySession[session.id] ??= []).add(session);
  }
  final all = operations.toList(growable: false);
  final opCounts = <String, int>{};
  final sessionCounts = <String, int>{};
  for (final op in all) {
    opCounts.update(op.id, (n) => n + 1, ifAbsent: () => 1);
    sessionCounts.update(op.sessionId, (n) => n + 1, ifAbsent: () => 1);
  }
  final counts = {for (final status in SyncStatus.values) status: 0};
  final rows = <SyncRow>[];
  for (final op in all) {
    final s = op.sync;
    final matches = bySession[op.sessionId] ?? const <WorkSession>[];
    final session = matches.length == 1 ? matches.single : null;
    final issues = <SyncIntegrityIssue>[
      if (op.id.trim().isEmpty || op.sessionId.trim().isEmpty)
        SyncIntegrityIssue.invalidIdentity,
      if (opCounts[op.id] != 1) SyncIntegrityIssue.duplicateOperation,
      if (sessionCounts[op.sessionId] != 1)
        SyncIntegrityIssue.duplicateSessionOperation,
      if (matches.isEmpty) SyncIntegrityIssue.missingSession,
      if (matches.length > 1) SyncIntegrityIssue.ambiguousSession,
      if (session != null && session.state != WorkState.completedLocally)
        SyncIntegrityIssue.incompleteSession,
      if (s.attempts < 0) SyncIntegrityIssue.invalidAttempts,
      if (s.status == SyncStatus.inFlight &&
          (s.attemptToken == null || s.attemptToken!.trim().isEmpty))
        SyncIntegrityIssue.missingClaim,
      if (s.status == SyncStatus.retryScheduled && s.nextAttemptAt == null)
        SyncIntegrityIssue.missingSchedule,
      if (s.status == SyncStatus.confirmed &&
          (s.receipt == null || s.receipt!.trim().isEmpty))
        SyncIntegrityIssue.missingReceipt,
    ];
    final invalid = issues.isNotEmpty;
    counts.update(s.status, (n) => n + 1);
    rows.add(SyncRow(
      status: s.status,
      attempts: s.attempts < 0 ? null : s.attempts,
      scheduledAt: s.status == SyncStatus.retryScheduled ? s.nextAttemptAt : null,
      session: invalid ? null : session,
      inconsistent: invalid,
      createdAt: op.createdAt.toUtc(),
      reason: _reviewReason(s),
      issues: List.unmodifiable(issues),
    ));
  }
  final missing = bySession.values.expand((records) => records).where(
    (session) => session.state == WorkState.completedLocally &&
      !sessionCounts.containsKey(session.id),
  ).length;
  return SyncProjection._(rows, counts, missing);
}
