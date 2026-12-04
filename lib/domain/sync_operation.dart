/// Local operation lifecycle. These are not backend HTTP status codes.
enum SyncStatus { blocked, pending, inFlight, retryScheduled, unknownOutcome, conflict, rejected, confirmed }

enum SyncOutcomeKind { confirmed, definitelyNotApplied, unknown, conflict, rejected }

/// Only a verified transport adapter may construct a definitive outcome.
/// A timeout, ambiguous response, or parsing failure must be unknown.
class SyncOutcome {
  const SyncOutcome(this.kind, {this.receipt});
  final SyncOutcomeKind kind;
  final String? receipt;
}

class SyncSnapshot {
  const SyncSnapshot({required this.status, this.attempts = 0,
    this.attemptToken, this.nextAttemptAt, this.receipt, this.reasonCode});
  final SyncStatus status;
  final int attempts;
  final String? attemptToken, receipt, reasonCode;
  final DateTime? nextAttemptAt;

  bool isEligible(DateTime now) => status == SyncStatus.pending ||
      (status == SyncStatus.retryScheduled && nextAttemptAt != null &&
        !nextAttemptAt!.isAfter(now));

  SyncSnapshot release() {
    if (status != SyncStatus.blocked) throw StateError('Expected blocked operation.');
    return SyncSnapshot(status: SyncStatus.pending, attempts: attempts);
  }

  SyncSnapshot claim(String token, DateTime now) {
    if (!isEligible(now) || token.trim().isEmpty) throw StateError('Operation not eligible.');
    return SyncSnapshot(status: SyncStatus.inFlight, attempts: attempts + 1, attemptToken: token);
  }

  SyncSnapshot recoverInterrupted() {
    if (status != SyncStatus.inFlight) throw StateError('Expected in-flight operation.');
    return SyncSnapshot(status: SyncStatus.unknownOutcome, attempts: attempts,
      reasonCode: 'interrupted');
  }

  SyncSnapshot settle(String token, SyncOutcome outcome, DateTime now) {
    if (status != SyncStatus.inFlight || attemptToken != token) {
      throw StateError('Stale attempt.');
    }
    return _resolve(outcome, now);
  }

  SyncSnapshot reconcile(SyncOutcome outcome, DateTime now) {
    if (status != SyncStatus.unknownOutcome) throw StateError('Expected unknown outcome.');
    return _resolve(outcome, now);
  }

  SyncSnapshot _resolve(SyncOutcome outcome, DateTime now) {
    switch (outcome.kind) {
      case SyncOutcomeKind.confirmed:
        final proof = outcome.receipt;
        if (proof == null || proof.trim().isEmpty) {
          return SyncSnapshot(status: SyncStatus.unknownOutcome, attempts: attempts,
            reasonCode: 'missing_receipt');
        }
        return SyncSnapshot(status: SyncStatus.confirmed, attempts: attempts, receipt: proof);
      case SyncOutcomeKind.definitelyNotApplied:
        // Only a verified adapter may guarantee non-application. Bounded backoff.
        if (attempts >= 5) {
          return SyncSnapshot(status: SyncStatus.rejected, attempts: attempts,
            reasonCode: 'retry_limit');
        }
        final exponent = attempts.clamp(0, 6).toInt();
        return SyncSnapshot(status: SyncStatus.retryScheduled, attempts: attempts,
          nextAttemptAt: now.toUtc().add(Duration(seconds: 5 * (1 << exponent))),
          reasonCode: 'not_applied');
      case SyncOutcomeKind.unknown:
        return SyncSnapshot(status: SyncStatus.unknownOutcome, attempts: attempts,
          reasonCode: 'outcome_unknown');
      case SyncOutcomeKind.conflict:
        return SyncSnapshot(status: SyncStatus.conflict, attempts: attempts,
          reasonCode: 'conflict');
      case SyncOutcomeKind.rejected:
        return SyncSnapshot(status: SyncStatus.rejected, attempts: attempts,
          reasonCode: 'rejected');
    }
  }
}

/// Payload is a local record snapshot, NOT an API request body.
class ClaimedOperation {
  const ClaimedOperation({required this.id, required this.token, required this.payload});
  final String id, token, payload;
}

abstract interface class SyncStore {
  Future<ClaimedOperation?> claimNext({required String token, required DateTime now});
  Future<void> settle(String id, String token, SyncOutcome outcome, DateTime now);
}

abstract interface class SyncTransport {
  /// Implement only after backend contract verification. Never log payload.
  Future<SyncOutcome> submit(ClaimedOperation operation);
}

/// Deliberately not registered in the demo application. A transport must
/// enforce auth/scope, verified contract and idempotency before use.
class SyncProcessor {
  SyncProcessor({required this.store, required this.transport,
    required this.clock, required this.newToken});
  final SyncStore store;
  final SyncTransport transport;
  final DateTime Function() clock;
  final String Function() newToken;
  bool _running = false;

  Future<bool> runOne() async {
    if (_running) return false;
    _running = true;
    try {
      final op = await store.claimNext(token: newToken(), now: clock());
      if (op == null) return false;
      SyncOutcome outcome;
      try {
        outcome = await transport.submit(op);
      } catch (_) {
        outcome = const SyncOutcome(SyncOutcomeKind.unknown);
      }
      // A settlement failure leaves the durable claim in flight. Recovery
      // must mark it unknown, never blindly resend it.
      await store.settle(op.id, op.token, outcome, clock());
      return true;
    } finally {
      _running = false;
    }
  }
}
