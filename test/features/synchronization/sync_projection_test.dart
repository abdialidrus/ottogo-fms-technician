import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/sync_operation.dart';
import 'package:ottogo_fms_technician/domain/work_repository.dart';
import 'package:ottogo_fms_technician/domain/work_session.dart';
import 'package:ottogo_fms_technician/features/synchronization/domain/sync_projection.dart';

final date = DateTime.utc(2026);
WorkSession work(String id, {WorkState state = WorkState.completedLocally}) =>
  WorkSession(id: id, kind: WorkKind.installation, createdAt: date,
    updatedAt: date, state: state);
PendingOperation op(String id, String session, SyncSnapshot snapshot) =>
  PendingOperation(id: id, sessionId: session, createdAt: date, sync: snapshot);

void main() {
  test('review reason is allowlisted and must match recorded status', () {
    final value = projectDemoSync(sessions: [work('a'), work('b'), work('c')], operations: [
      op('a','a',const SyncSnapshot(status: SyncStatus.unknownOutcome,
        reasonCode: 'interrupted')),
      op('b','b',const SyncSnapshot(status: SyncStatus.blocked,
        reasonCode: 'interrupted')),
      op('c','c',const SyncSnapshot(status: SyncStatus.unknownOutcome,
        reasonCode: 'untrusted-value')),
    ]);
    expect(value.rows.map((r) => r.reason), [
      SyncReviewReason.interrupted, SyncReviewReason.unspecified,
      SyncReviewReason.unspecified,
    ]);
    expect(value.rows.first.createdAt, date);
    expect(value.filtered(null, attentionOnly: true), hasLength(3));
    expect(value.filtered(SyncStatus.blocked, attentionOnly: true), hasLength(1));
    expect(value.dispatchEnabled, isFalse);
  });

  test('typed integrity issues retain status but hide invalid work joins', () {
    final value = projectDemoSync(sessions: [], operations: [
      op('a','missing',const SyncSnapshot(status: SyncStatus.confirmed)),
    ]);
    final row = value.rows.single;
    expect(row.issues, [SyncIntegrityIssue.missingSession,
      SyncIntegrityIssue.missingReceipt]);
    expect(row.status, SyncStatus.confirmed);
    expect(row.mayOpen, isFalse);
    expect(row.needsAttention, isTrue);
    expect(() => row.issues.clear(), throwsUnsupportedError);
  });

  test('completed work missing outbox is flagged without inventing operation', () {
    final value = projectDemoSync(sessions: [work('missing'),
      work('draft', state: WorkState.draft), work('present')], operations: [
      op('o', 'present', const SyncSnapshot(status: SyncStatus.blocked)),
    ]);
    expect(value.missingOutboxCount, 1);
    expect(value.rows, hasLength(1));
    expect(value.counts[SyncStatus.blocked], 1);
    expect(value.dispatchEnabled, isFalse);
  });

  test('every recorded status counted, immutable and dispatch disabled', () {
    final sessions = [for (final s in SyncStatus.values) work(s.name)];
    final operations = [for (final s in SyncStatus.values)
      op(s.name, s.name, SyncSnapshot(status: s,
        attemptToken: s == SyncStatus.inFlight ? 'synthetic-attempt' : null,
        receipt: s == SyncStatus.confirmed ? 'synthetic-receipt' : null,
        nextAttemptAt: s == SyncStatus.retryScheduled ? date : null))];
    final value = projectDemoSync(operations: operations, sessions: sessions);
    expect(value.dispatchEnabled, isFalse);
    expect(value.rows.length, SyncStatus.values.length);
    expect(value.counts.values, everyElement(1));
    expect(value.reconciliationCount, 1);
    expect(value.filtered(SyncStatus.unknownOutcome).single.needsReconciliation, isTrue);
    expect(() => value.rows.clear(), throwsUnsupportedError);
    expect(() => value.counts.clear(), throwsUnsupportedError);
  });

  test('unknown outcome never converted into retry or confirmation', () {
    final value = projectDemoSync(sessions: [work('w')], operations: [
      op('o','w',const SyncSnapshot(status: SyncStatus.unknownOutcome, attempts: 2)),
    ]);
    expect(value.rows.single.status, SyncStatus.unknownOutcome);
    expect(value.rows.single.needsReconciliation, isTrue);
    expect(value.rows.single.scheduledAt, isNull);
  });

  test('missing confirmation receipt, claim token or retry schedule flagged', () {
    for (final status in [SyncStatus.confirmed, SyncStatus.inFlight, SyncStatus.retryScheduled]) {
      final value = projectDemoSync(sessions: [work('w')], operations: [
        op('o','w',SyncSnapshot(status: status)),
      ]);
      expect(value.rows.single.inconsistent, isTrue);
      expect(value.rows.single.needsReconciliation, isTrue);
      expect(value.rows.single.mayOpen, isFalse);
      expect(value.rows.single.status, status);
    }
  });

  test('missing, duplicate or draft session cannot become an openable join', () {
    for (final sessions in <List<WorkSession>>[[], [work('w'),work('w')],
      [work('w',state: WorkState.draft)]]) {
      final result = projectDemoSync(sessions: sessions, operations: [
        op('o','w',const SyncSnapshot(status: SyncStatus.blocked)),
      ]);
      expect(result.rows.single.inconsistent, isTrue);
      expect(result.rows.single.session, isNull);
    }
  });

  test('duplicate operation or session identity and negative attempts flagged', () {
    final result = projectDemoSync(sessions: [work('w'),work('x'),work('y')],
      operations: [
        op('a','w',const SyncSnapshot(status: SyncStatus.blocked)),
        op('a','x',const SyncSnapshot(status: SyncStatus.blocked)),
        op('b','x',const SyncSnapshot(status: SyncStatus.blocked)),
        op('c','y',const SyncSnapshot(status: SyncStatus.blocked,attempts: -1)),
      ]);
    expect(result.rows.every((row) => row.inconsistent), isTrue);
    expect(result.rows.last.attempts, isNull);
    expect(result.reconciliationCount, 4);
  });

  test('schedule only projected for retry status; nothing executes', () {
    final value = projectDemoSync(sessions: [work('w'),work('x')], operations: [
      op('a','w',SyncSnapshot(status: SyncStatus.retryScheduled,nextAttemptAt: date)),
      op('b','x',SyncSnapshot(status: SyncStatus.blocked,nextAttemptAt: date)),
    ]);
    expect(value.rows.first.scheduledAt, date);
    expect(value.rows.last.scheduledAt, isNull);
    expect(value.dispatchEnabled, isFalse);
  });
}
