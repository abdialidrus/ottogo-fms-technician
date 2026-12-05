import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/session/domain/session_fault_policy.dart';
import 'package:ottogo_fms_technician/core/session/domain/session_models.dart';
import 'package:ottogo_fms_technician/core/session/domain/session_ports.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';

AccountStoreIdentity owner({
  String account = 'synthetic-a',
  StorageEnvironment environment = StorageEnvironment.development,
  String base = 'https://session.example.invalid/api/',
}) => AccountStoreIdentity(
  environment: environment,
  apiBase: Uri.parse(base),
  accountId: account,
);

OnlineIdentityEvidence evidence({
  AccountStoreIdentity? login,
  AccountStoreIdentity? profile,
  bool loginActive = true,
  bool profileActive = true,
  bool? orgActive = true,
  bool firstLogin = false,
}) => OnlineIdentityEvidence(
  loginOwner: login ?? owner(),
  profileOwner: profile ?? owner(),
  loginActive: loginActive,
  profileActive: profileActive,
  organizationActive: orgActive,
  firstLogin: firstLogin,
);

void main() {
  test('initial view is locked and diagnostics contain no identity', () {
    const view = SessionView.initial();
    expect(view.phase, SessionPhase.locked);
    expect(view.reason, SessionLockReason.initial);
    expect(view.toString(), 'SessionView(locked)');
    expect(evidence().toString(), 'OnlineIdentityEvidence(redacted)');
  });

  test('matching active online identity is candidate only', () {
    expect(SessionIdentityCheck.evaluate(owner(), evidence()),
        IdentityDisposition.candidateOnly);
    expect(OfflineAdmissionPolicy.evaluate(), OfflineAdmission.disabled);
  });

  test('login and profile must match the expected account exactly', () {
    final other = owner(account: 'synthetic-b');
    for (final candidate in [
      evidence(login: other),
      evidence(profile: other),
      evidence(login: other, profile: other),
    ]) {
      expect(SessionIdentityCheck.evaluate(owner(), candidate),
          IdentityDisposition.identityMismatch);
    }
  });

  test('same account on another environment or origin is rejected', () {
    for (final other in [
      owner(environment: StorageEnvironment.staging),
      owner(base: 'https://other.example.invalid/api/'),
      owner(base: 'https://session.example.invalid:8443/api/'),
    ]) {
      expect(SessionIdentityCheck.evaluate(owner(),
          evidence(login: other, profile: other)),
          IdentityDisposition.identityMismatch);
    }
  });

  test('inactive login, profile or organization blocks identity', () {
    for (final candidate in [
      evidence(loginActive: false),
      evidence(profileActive: false),
      evidence(orgActive: false),
    ]) {
      expect(SessionIdentityCheck.evaluate(owner(), candidate),
          IdentityDisposition.inactive);
    }
  });

  test('unknown organization and unresolved first login are denied', () {
    expect(SessionIdentityCheck.evaluate(owner(), evidence(orgActive: null)),
        IdentityDisposition.organizationUnverified);
    expect(SessionIdentityCheck.evaluate(owner(), evidence(firstLogin: true)),
        IdentityDisposition.firstLoginUnresolved);
  });

  test('attempt identities are distinct even without an account switch', () {
    final a = SessionAttempt();
    final b = SessionAttempt();
    expect(identical(a, b), isFalse);
    expect(a.toString(), 'SessionAttempt(redacted)');
  });

  test('authentication failure suspends rather than enabling offline', () {
    for (final context in SessionFaultContext.values) {
      expect(SessionFaultPolicy.evaluate(const AuthenticationFailure(), context),
          SessionFaultAction.suspendAndHide);
    }
    expect(OfflineAdmissionPolicy.evaluate(), OfflineAdmission.disabled);
  });

  test('inactive and security failures invalidate both contexts', () {
    for (final failure in [const InactiveAccountFailure(), const SecurityFailure()]) {
      for (final context in SessionFaultContext.values) {
        expect(SessionFaultPolicy.evaluate(failure, context),
            SessionFaultAction.invalidateAndClose);
      }
    }
  });

  test('profile rejection and scoped resource rejection differ', () {
    for (final failure in [
      const AuthorizationFailure(), const InvalidResponseFailure(),
    ]) {
      expect(SessionFaultPolicy.evaluate(failure,
          SessionFaultContext.profileVerification),
          SessionFaultAction.invalidateAndClose);
      expect(SessionFaultPolicy.evaluate(failure,
          SessionFaultContext.scopedResource),
          SessionFaultAction.blockAffectedScope);
    }
  });

  test('transient and storage failures never create offline permission', () {
    for (final failure in [
      const NetworkFailure(), const TimeoutFailure(), ServerFailure(503),
      const StorageFailure(), RateLimitFailure(),
    ]) {
      for (final context in SessionFaultContext.values) {
        expect(SessionFaultPolicy.evaluate(failure, context),
            SessionFaultAction.suspendAndHide);
      }
    }
  });

  test('cancelled results are discarded, not treated as successful', () {
    for (final context in SessionFaultContext.values) {
      expect(SessionFaultPolicy.evaluate(const CancelledFailure(), context),
          SessionFaultAction.discardCancelled);
    }
  });
}
