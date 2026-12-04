import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/sync_operation.dart';

class FakeStore implements SyncStore {
  SyncSnapshot snapshot = const SyncSnapshot(status: SyncStatus.pending);
  bool failSettlement = false;
  @override
  Future<ClaimedOperation?> claimNext({required String token, required DateTime now}) async {
    if (!snapshot.isEligible(now)) return null;
    snapshot = snapshot.claim(token, now);
    return ClaimedOperation(id: 'local', token: token, payload: '{}');
  }
  @override
  Future<void> settle(String id, String token, SyncOutcome outcome, DateTime now) async {
    if (failSettlement) throw StateError('Synthetic write failure');
    snapshot = snapshot.settle(token, outcome, now);
  }
}

class FailingTransport implements SyncTransport {
  int calls = 0;
  @override
  Future<SyncOutcome> submit(ClaimedOperation operation) async {
    calls++;
    throw StateError('Synthetic lost response');
  }
}

void main() {
  final now = DateTime.utc(2026, 12, 4);
  const blocked = SyncSnapshot(status: SyncStatus.blocked);

  test('blocked is not eligible; stale attempt cannot settle', () {
    expect(blocked.isEligible(now), false);
    final active = blocked.release().claim('attempt-a', now);
    expect(active.attempts, 1);
    expect(() => active.settle('old', const SyncOutcome(SyncOutcomeKind.unknown), now), throwsStateError);
  });
  test('interruption or ambiguous result cannot automatically retry', () {
    final active = blocked.release().claim('a', now);
    final recovered = active.recoverInterrupted();
    expect(recovered.status, SyncStatus.unknownOutcome);
    expect(recovered.isEligible(now.add(const Duration(days: 1))), false);
    expect(() => recovered.claim('b', now), throwsStateError);
  });
  test('only definitive non-application schedules retry', () {
    final active = blocked.release().claim('a', now);
    final unknown = active.settle('a', const SyncOutcome(SyncOutcomeKind.unknown), now);
    final retry = unknown.reconcile(const SyncOutcome(SyncOutcomeKind.definitelyNotApplied), now);
    expect(retry.status, SyncStatus.retryScheduled);
    expect(retry.isEligible(now), false);
    expect(retry.isEligible(retry.nextAttemptAt!), true);
  });
  test('confirmation without proof stays unknown', () {
    final active = blocked.release().claim('a', now);
    final result = active.settle('a', const SyncOutcome(SyncOutcomeKind.confirmed), now);
    expect(result.status, SyncStatus.unknownOutcome);
    final confirmed = result.reconcile(const SyncOutcome(SyncOutcomeKind.confirmed, receipt: 'synthetic-receipt'), now);
    expect(confirmed.status, SyncStatus.confirmed);
    expect(confirmed.isEligible(now), false);
  });
  test('retry budget exhausted is not automatically eligible', () {
    const active = SyncSnapshot(status: SyncStatus.inFlight, attempts: 5, attemptToken: 'a');
    final result = active.settle('a', const SyncOutcome(SyncOutcomeKind.definitelyNotApplied), now);
    expect(result.status, SyncStatus.rejected);
    expect(result.isEligible(now), false);
  });
  test('transport exception is unknown; processor does not resend', () async {
    final store = FakeStore();
    final transport = FailingTransport();
    final processor = SyncProcessor(store: store, transport: transport, clock: () => now, newToken: () => 'a');
    expect(await processor.runOne(), true);
    expect(store.snapshot.status, SyncStatus.unknownOutcome);
    expect(await processor.runOne(), false);
    expect(transport.calls, 1);
  });
  test('failed settlement leaves a durable claim for recovery', () async {
    final store = FakeStore()..failSettlement = true;
    final transport = FailingTransport();
    final processor = SyncProcessor(store: store, transport: transport, clock: () => now, newToken: () => 'a');
    await expectLater(processor.runOne(), throwsStateError);
    expect(store.snapshot.status, SyncStatus.inFlight);
    expect(store.snapshot.recoverInterrupted().status, SyncStatus.unknownOutcome);
  });
}
