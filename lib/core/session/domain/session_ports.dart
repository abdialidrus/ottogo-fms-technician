import '../../domain/result/result.dart';
import '../../storage/domain/storage_identity.dart';
import 'session_models.dart';

/// Future trusted policy adapter. Must use fresh reviewed profile evidence,
/// explicit allowed module/action/group mapping and a non-reused entitlement
/// epoch from the session owner. No mapping is implemented in A. The set is
/// an input to admission, never authorization merely by being nonempty.
abstract interface class SessionEntitlementSource {
  Future<Result<Set<WorkspaceIdentity>>> evaluate(
    SessionAttempt attempt,
    AccountStoreIdentity expected,
    OnlineIdentityEvidence evidence,
  );
}

enum SessionCleanupOutcome {
  /// Resources closed, all admitted operations accounted for.
  closed,

  /// Closed, but at least one operation has an unresolved durable outcome.
  /// Future session admission must remain blocked pending reconciliation.
  closedRequiresReview,

  /// Closure or cleanup cannot be established. No replacement owner.
  closeUnconfirmed,
}

/// Future implementation must own cancellation, projection visibility,
/// exclusive writer/connection, admitted work, credentials and close/drain.
/// No resource opener or platform implementation is supplied here.
abstract interface class SessionResourceOwner {
  /// Synchronous, idempotent and fail-closed; revoke admission, hide
  /// projections, stop dispatch and initiate cancellation. A late result
  /// cannot restore visibility. Does not claim to cancel submitted commits.
  void revoke(SessionAttempt attempt, SessionLockReason reason);

  /// Wait for admitted operations to settle and close resources. Return
  /// closedRequiresReview for unknown commit/dispatch outcomes. On thrown
  /// or ambiguous cleanup, coordinator must treat closure as unconfirmed.
  /// Preserve encrypted artifacts/keys and unsent work; no destructive reset.
  Future<SessionCleanupOutcome> drainAndClose(SessionAttempt attempt);
}

/// Contract for a future separately approved offline lease evaluator.
/// A has deliberately no lease-issuing/restore interface or allow result.
/// A successful online identity check cannot create an offline session.
enum OfflineAdmission { disabled }

abstract final class OfflineAdmissionPolicy {
  static OfflineAdmission evaluate() => OfflineAdmission.disabled;
}
