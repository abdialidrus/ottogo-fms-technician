import '../../storage/domain/storage_identity.dart';
import '../../storage/domain/store_lifecycle_models.dart';

/// Installation identifier is an opaque provisioned identity, not IMEI,
/// advertising ID or a user-entered device name. No native provisioning here.
final class OfflineLeaseBinding {
  const OfflineLeaseBinding({
    required this.scope,
    required this.storeId,
    required this.installationId,
    required this.policyRevision,
  });

  final WorkspaceIdentity scope;
  final StoreId storeId;
  final String installationId;
  final String policyRevision;

  @override
  bool operator ==(Object other) => other is OfflineLeaseBinding &&
      other.scope == scope && other.storeId == storeId &&
      other.installationId == installationId &&
      other.policyRevision == policyRevision;

  @override
  int get hashCode => Object.hash(scope, storeId, installationId, policyRevision);

  @override
  String toString() => 'OfflineLeaseBinding(redacted)';
}

/// Identity of a continuous clock observation interval, not a boot attestation.
/// A new process or unproven continuity must use a different object.
final class ClockContinuity {
  ClockContinuity();
}

final class LeaseClockSample {
  const LeaseClockSample({
    required this.utc,
    required this.elapsed,
    required this.continuity,
  });

  final DateTime utc;
  final Duration elapsed;
  final ClockContinuity continuity;
}

/// Candidate local lease facts only. No signature, serialization, issuance,
/// persistent storage, token, or proof of backend approval.
final class OfflineLeaseFacts {
  const OfflineLeaseFacts({
    required this.binding,
    required this.verifiedAt,
    required this.expiresAt,
  });

  final OfflineLeaseBinding binding;
  final LeaseClockSample verifiedAt;
  final DateTime expiresAt;

  @override
  String toString() => 'OfflineLeaseFacts(redacted)';
}

enum LocalUnlockOutcome { verified, rejected, cancelled, unavailable }

/// One-use, instance-bound challenge. Constructed only by the fixture gate.
/// A native authentication adapter is NOT implemented. Even a verified
/// outcome would establish local user presence, not backend permission.
final class OfflineUnlockChallenge {
  OfflineUnlockChallenge._();
}

/// No operational allow result. Candidate-only means the synthetic checks
/// passed at one observation; it is not a persistent lease or access grant.
enum OfflineUnlockDecision {
  denied,
  expired,
  clockUntrusted,
  bindingMismatch,
  invalidLease,
  syntheticCandidateOnly,
}

/// Synthetic-only clock and one-use unlock rehearsal. This class does not
/// open a store, restore a session, dispatch operations or issue a lease.
/// Caller-provided samples and outcomes are not trusted platform evidence.
final class SyntheticOfflineUnlockGate {
  SyntheticOfflineUnlockGate({
    required OfflineLeaseFacts lease,
    required OfflineLeaseBinding expected,
    required Duration fixtureMaximum,
  }) : _lease = lease,
       _expected = expected,
       _maximum = fixtureMaximum,
       _last = lease.verifiedAt;

  final OfflineLeaseFacts _lease;
  final OfflineLeaseBinding _expected;
  final Duration _maximum;
  LeaseClockSample _last;
  OfflineUnlockChallenge? _pending;
  bool _invalidated = false;

  OfflineUnlockDecision _check(LeaseClockSample now) {
    if (_invalidated) return OfflineUnlockDecision.denied;
    final binding = _expected;
    final scope = binding.scope;
    // Deliberately fixed fixture namespace; not a production host allowlist.
    if (_lease.binding != binding ||
        scope.owner.environment != StorageEnvironment.development ||
        scope.owner.apiBase != Uri.parse(
          'https://session-fixture.example.invalid/api/',
        ) ||
        (scope.owner.accountId != 'synthetic-a' &&
         scope.owner.accountId != 'synthetic-b') ||
        scope.organizationId != 'org-a' || scope.groupId != 'group-a' ||
        scope.epoch != 'epoch-a' ||
        binding.installationId != 'synthetic-installation' ||
        binding.policyRevision != 'fixture-policy-v1') {
      return _block(OfflineUnlockDecision.bindingMismatch);
    }
    final anchor = _lease.verifiedAt;
    final lifetime = _lease.expiresAt.difference(anchor.utc);
    if (!anchor.utc.isUtc || !_lease.expiresAt.isUtc ||
        anchor.elapsed.isNegative || _maximum <= Duration.zero ||
        lifetime <= Duration.zero || lifetime > _maximum) {
      return _block(OfflineUnlockDecision.invalidLease);
    }
    if (!now.utc.isUtc || now.elapsed.isNegative ||
        !identical(now.continuity, anchor.continuity) ||
        now.elapsed < _last.elapsed || now.utc.isBefore(_last.utc)) {
      return _block(OfflineUnlockDecision.clockUntrusted);
    }
    // Strict zero-tolerance fixture policy. A wall clock that advances less
    // than the monotonic delta is suspicious; forward jumps never extend time.
    final delta = now.elapsed - _last.elapsed;
    if (now.utc.difference(_last.utc) < delta) {
      return _block(OfflineUnlockDecision.clockUntrusted);
    }
    if (!now.utc.isBefore(_lease.expiresAt) ||
        now.elapsed - anchor.elapsed >= lifetime) {
      return _block(OfflineUnlockDecision.expired);
    }
    _last = now;
    return OfflineUnlockDecision.syntheticCandidateOnly;
  }

  OfflineUnlockDecision _block(OfflineUnlockDecision reason) {
    invalidate();
    return reason;
  }

  /// Read-only observation of candidate lease validity, with high-water
  /// tracking. Any temporal/binding failure latches the instance closed.
  OfflineUnlockDecision inspect(LeaseClockSample now) => _check(now);

  OfflineUnlockChallenge? begin(LeaseClockSample now) {
    if (_check(now) != OfflineUnlockDecision.syntheticCandidateOnly ||
        _pending != null) {
      return null;
    }
    final challenge = OfflineUnlockChallenge._();
    _pending = challenge;
    return challenge;
  }

  /// Matching challenges are consumed on every outcome, including rejection.
  /// Recheck lease after the asynchronous local prompt returns. No persistent
  /// unlock state is created; caller may not treat result as ongoing access.
  OfflineUnlockDecision complete(
    OfflineUnlockChallenge challenge,
    LocalUnlockOutcome outcome,
    LeaseClockSample now,
  ) {
    if (!identical(_pending, challenge) || _invalidated) {
      return OfflineUnlockDecision.denied;
    }
    _pending = null;
    final checked = _check(now);
    if (checked != OfflineUnlockDecision.syntheticCandidateOnly) return checked;
    return outcome == LocalUnlockOutcome.verified
        ? OfflineUnlockDecision.syntheticCandidateOnly
        : OfflineUnlockDecision.denied;
  }

  /// Logout, scope change, revocation or uncertain lifecycle permanently
  /// invalidates this in-memory instance. No renewal or reset operation.
  void invalidate() {
    _invalidated = true;
    _pending = null;
  }
}
