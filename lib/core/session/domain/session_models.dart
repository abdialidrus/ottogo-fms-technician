import '../../storage/domain/storage_identity.dart';

/// Internal lifecycle vocabulary. No operational session is created in A.
/// UI projections carry only phase and a safe reason, never credentials,
/// profile fields, account identifiers, keys or a database handle.
enum SessionPhase {
  locked,
  checkingIdentity,
  awaitingEntitlement,
  awaitingResources,
  active,
  suspended,
  closing,
  blocked,
}

enum SessionLockReason {
  initial,
  logout,
  accountChanged,
  workspaceChanged,
  authenticationRequired,
  inactive,
  identityMismatch,
  firstLoginUnresolved,
  authorizationUnverified,
  profileUnavailable,
  securityFailure,
  storageUnavailable,
  cleanupFailed,
  reconciliationRequired,
  leaseExpired,
}

final class SessionView {
  const SessionView({required this.phase, required this.reason});

  const SessionView.initial()
    : phase = SessionPhase.locked,
      reason = SessionLockReason.initial;

  final SessionPhase phase;
  final SessionLockReason? reason;

  @override
  String toString() => 'SessionView(${phase.name})';
}

/// Opaque, non-serializable in-process identity. A new object is required
/// for each admission attempt, even for the same account/workspace.
/// Construction does not grant authority: only the future coordinator's
/// private current reference and phase can admit a matching attempt.
final class SessionAttempt {
  SessionAttempt();

  @override
  String toString() => 'SessionAttempt(redacted)';
}

/// Candidate facts from one fresh login and its subsequent profile response.
/// A future trusted adapter must obtain both from the same validated API
/// origin and issued credential, and reject stale attempts. This object
/// does not prove provenance and never carries a credential. No role,
/// feature, module or group mapping is inferred in A.
final class OnlineIdentityEvidence {
  const OnlineIdentityEvidence({
    required this.loginOwner,
    required this.profileOwner,
    required this.loginActive,
    required this.profileActive,
    required this.organizationActive,
    required this.firstLogin,
  });

  final AccountStoreIdentity loginOwner;
  final AccountStoreIdentity profileOwner;
  final bool loginActive;
  final bool profileActive;
  final bool? organizationActive;
  final bool firstLogin;

  @override
  String toString() => 'OnlineIdentityEvidence(redacted)';
}

enum IdentityDisposition {
  candidateOnly,
  identityMismatch,
  inactive,
  organizationUnverified,
  firstLoginUnresolved,
}

/// Pure identity consistency check, NOT authentication or authorization.
/// Even candidateOnly must await entitlement policy, resource admission
/// and actual M10.2 acceptance. Unknown organization status fails closed;
/// this is a conservative local proposal, not a backend contract assertion.
abstract final class SessionIdentityCheck {
  static IdentityDisposition evaluate(
    AccountStoreIdentity expected,
    OnlineIdentityEvidence evidence,
  ) {
    if (expected != evidence.loginOwner ||
        expected != evidence.profileOwner) {
      return IdentityDisposition.identityMismatch;
    }
    if (!evidence.loginActive ||
        !evidence.profileActive ||
        evidence.organizationActive == false) {
      return IdentityDisposition.inactive;
    }
    if (evidence.organizationActive != true) {
      return IdentityDisposition.organizationUnverified;
    }
    if (evidence.firstLogin) {
      return IdentityDisposition.firstLoginUnresolved;
    }
    return IdentityDisposition.candidateOnly;
  }
}
