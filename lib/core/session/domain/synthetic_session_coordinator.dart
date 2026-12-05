import 'dart:async';

import '../../domain/failure/failure.dart';
import '../../domain/result/result.dart';
import '../../storage/domain/storage_identity.dart';
import 'offline_lease.dart';
import 'profile_entitlement_facts.dart';
import 'session_fault_policy.dart';
import 'session_models.dart';
import 'session_ports.dart';
import 'synthetic_entitlement_policy.dart';

enum SyntheticAdmissionOutcome { simulatedActive, rejected, superseded, busy }

/// Cooperative signal only: cannot prove cancellation of transport or commit.
final class SyntheticReadCancellation {
  SyntheticReadCancellation._();
  final _signal = Completer<void>();

  bool get isCancelled => _signal.isCompleted;
  Future<void> get whenCancelled => _signal.future;

  void _cancel() {
    if (!_signal.isCompleted) _signal.complete();
  }
}

/// Test rehearsal only. Never obtain credentials or call a network endpoint.
abstract interface class SyntheticIdentitySource {
  Future<Result<OnlineIdentityEvidence>> check(SessionAttempt attempt);
}

/// Synthetic-only profile source. Must return facts for the same attempt
/// as identity verification. This is a fake adapter contract, not proof
/// of response authenticity or freshness.
abstract interface class SyntheticProfileSource {
  Future<Result<ProfileEntitlementFacts>> profile(
    SessionAttempt attempt, AccountStoreIdentity expected,
  );
}

/// Fake resource ownership only. No DB handle, token, lease or real adapter.
abstract interface class SyntheticSessionResources implements SessionResourceOwner {
  Future<Result<void>> prepare(
    SessionAttempt attempt,
    WorkspaceIdentity scope,
  );
}

/// Isolated single-instance state machine. No operational composition,
/// credential access, offline restore or authorization grant. The active
/// state and mayExposeSynthetic are exclusively synthetic observations.
/// Ports must not await this coordinator's own cleanup from an admitted
/// callback, as cleanup waits for the admitted callback to settle.
final class SyntheticSessionCoordinator {
  SyntheticSessionCoordinator({
    required SyntheticIdentitySource identity,
    required SyntheticProfileSource profile,
    required SessionEntitlementSource entitlement,
    required SyntheticSessionResources resources,
  }) : _identity = identity,
       _profile = profile,
       _entitlement = entitlement,
       _resources = resources;

  final SyntheticIdentitySource _identity;
  final SyntheticProfileSource _profile;
  final SessionEntitlementSource _entitlement;
  final SyntheticSessionResources _resources;

  SessionView _view = const SessionView.initial();
  SessionAttempt? _current;
  WorkspaceIdentity? _scope;
  Completer<void>? _pending;
  Future<SessionCleanupOutcome>? _closing;
  final _reads = <SyntheticReadCancellation, Completer<void>>{};
  SyntheticOfflineUnlockGate? _leaseRestriction;
  Set<TechnicianOperation> _operations = const {};
  bool _useStarted = false;

  SessionView get view => _view;

  bool _activeFor(SessionAttempt attempt, WorkspaceIdentity scope) =>
      _view.phase == SessionPhase.active &&
      identical(_current, attempt) && _scope == scope;

  /// Recheck immediately before synchronous publication. A bound fixture
  /// lease is only an extra restriction, never an offline admission source.
  bool mayExposeSynthetic(
    SessionAttempt attempt,
    WorkspaceIdentity scope, {
    required TechnicianOperation operation,
    LeaseClockSample? now,
  }) {
    if (!_activeFor(attempt, scope) || !_operations.contains(operation)) {
      return false;
    }
    final allowed = _checkVisibility(attempt, scope, now);
    if (allowed) _useStarted = true;
    return allowed;
  }

  bool _checkVisibility(
    SessionAttempt attempt, WorkspaceIdentity scope, LeaseClockSample? now,
  ) {
    if (!_activeFor(attempt, scope)) return false;
    final restriction = _leaseRestriction;
    if (restriction == null) return true;
    final decision = now == null
        ? OfflineUnlockDecision.clockUntrusted
        : restriction.inspect(now);
    if (decision == OfflineUnlockDecision.syntheticCandidateOnly) return true;
    unawaited(invalidate(decision == OfflineUnlockDecision.expired
        ? SessionLockReason.leaseExpired : SessionLockReason.securityFailure));
    return false;
  }

  /// Install at most one optional fixture restriction on a simulated active
  /// session, before any admitted read or successful visibility check.
  /// A late first restriction closes the attempt instead of silently
  /// leaving an unrestricted session active. No restoration or renewal.
  bool restrictWithFixtureLease(
    SessionAttempt attempt,
    WorkspaceIdentity scope, {
    required OfflineLeaseFacts lease,
    required OfflineLeaseBinding expected,
    required Duration fixtureMaximum,
    required LeaseClockSample now,
  }) {
    if (!_activeFor(attempt, scope) || _leaseRestriction != null) {
      return false;
    }
    if (_useStarted || _reads.isNotEmpty) {
      unawaited(invalidate(SessionLockReason.securityFailure));
      return false;
    }
    if (expected.scope != scope) {
      unawaited(invalidate(SessionLockReason.securityFailure));
      return false;
    }
    _leaseRestriction = SyntheticOfflineUnlockGate(
      lease: lease, expected: expected, fixtureMaximum: fixtureMaximum,
    );
    return _checkVisibility(attempt, scope, now);
  }

  /// Accept only faults from the exact current active attempt and scope.
  /// This rehearsal owns only one workspace: blockAffectedScope hides and
  /// closes that workspace, rather than pretending to support partial grants.
  /// Suspension also drains; fresh admission is required after closure.
  bool reportSyntheticFault(
    SessionAttempt attempt,
    WorkspaceIdentity scope,
    Failure failure,
    SessionFaultContext context,
  ) {
    if (!_activeFor(attempt, scope)) return false;
    final action = SessionFaultPolicy.evaluate(failure, context);
    if (action == SessionFaultAction.discardCancelled) return false;
    unawaited(invalidate(_failureReason(failure)));
    return true;
  }

  bool _checkRead(
    SessionAttempt attempt, WorkspaceIdentity scope,
    TechnicianOperation operation,
    LeaseClockSample Function()? clock,
  ) {
    if (!_activeFor(attempt, scope) || !_operations.contains(operation)) {
      return false;
    }
    if (_leaseRestriction == null) return true;
    try {
      return mayExposeSynthetic(attempt, scope, operation: operation, now: clock?.call());
    } on Object {
      if (_activeFor(attempt, scope)) {
        unawaited(invalidate(SessionLockReason.securityFailure));
      }
      return false;
    }
  }

  /// Stage a synthetic read only. No writes, dispatch, publication or
  /// resource creation inside callback. Never await own cleanup in callback.
  /// Cancellation is cooperative; cleanup waits for actual settlement.
  Future<Result<T>> stageSyntheticRead<T>(
    SessionAttempt attempt,
    WorkspaceIdentity scope,
    Future<Result<T>> Function(SyntheticReadCancellation signal) read, {
    required TechnicianOperation operation,
    LeaseClockSample Function()? clock,
  }) async {
    if (!_checkRead(attempt, scope, operation, clock)) {
      return const Result.error(AuthorizationFailure());
    }
    _useStarted = true;
    final signal = SyntheticReadCancellation._();
    final settled = Completer<void>();
    _reads[signal] = settled;
    try {
      final result = await read(signal);
      if (signal.isCancelled || !_checkRead(attempt, scope, operation, clock)) {
        return const Result.error(CancelledFailure());
      }
      if (result is Err<T>) {
        reportSyntheticFault(
          attempt, scope, result.failure, SessionFaultContext.scopedResource,
        );
        // Never return potentially sensitive adapter metadata.
        return result.failure is CancelledFailure
            ? const Result.error(CancelledFailure())
            : const Result.error(AuthorizationFailure());
      }
      return result;
    } on Object {
      if (signal.isCancelled || !_activeFor(attempt, scope)) {
        return const Result.error(CancelledFailure());
      }
      reportSyntheticFault(attempt, scope, const SecurityFailure(),
          SessionFaultContext.scopedResource);
      return const Result.error(SecurityFailure());
    } finally {
      _reads.remove(signal);
      settled.complete();
    }
  }

  /// Only isolated fixture identities are accepted. Reentry requires a new
  /// attempt after confirmed closure; never queue or replace a live owner.
  Future<SyntheticAdmissionOutcome> start(WorkspaceIdentity requested) {
    if (_view.phase == SessionPhase.blocked) {
      return Future.value(SyntheticAdmissionOutcome.rejected);
    }
    if (_current != null || _pending != null || _closing != null) {
      return Future.value(SyntheticAdmissionOutcome.busy);
    }
    if (!_fixtureOwner(requested.owner)) {
      return Future.value(SyntheticAdmissionOutcome.rejected);
    }
    final attempt = SessionAttempt();
    final settled = Completer<void>();
    _current = attempt;
    _operations = const {};
    _useStarted = false;
    _scope = requested;
    _pending = settled;
    _view = const SessionView(phase: SessionPhase.checkingIdentity, reason: null);
    return _run(attempt, requested, settled);
  }

  static bool _fixtureOwner(AccountStoreIdentity owner) =>
      owner.environment == StorageEnvironment.development &&
      owner.apiBase == Uri.parse('https://session-fixture.example.invalid/api/') &&
      (owner.accountId == 'synthetic-a' || owner.accountId == 'synthetic-b');

  bool _isCurrent(SessionAttempt attempt) => identical(_current, attempt);

  Future<SyntheticAdmissionOutcome> _run(
    SessionAttempt attempt,
    WorkspaceIdentity requested,
    Completer<void> settled,
  ) async {
    SessionLockReason? rejection;
    try {
      rejection = await _evaluate(attempt, requested);
    } on Object {
      // Sanitize untrusted adapter errors. No raw exception or stack.
      rejection = SessionLockReason.securityFailure;
    } finally {
      _pending = null;
      settled.complete();
    }
    if (!_isCurrent(attempt)) return SyntheticAdmissionOutcome.superseded;
    if (rejection != null) {
      await invalidate(rejection);
      return SyntheticAdmissionOutcome.rejected;
    }
    _view = const SessionView(phase: SessionPhase.active, reason: null);
    return SyntheticAdmissionOutcome.simulatedActive;
  }

  Future<SessionLockReason?> _evaluate(
    SessionAttempt attempt,
    WorkspaceIdentity requested,
  ) async {
    final identity = await _identity.check(attempt);
    if (!_isCurrent(attempt)) return null;
    if (identity is! Ok<OnlineIdentityEvidence>) {
      return _failureReason((identity as Err<OnlineIdentityEvidence>).failure);
    }
    final evidence = identity.value;
    final disposition = SessionIdentityCheck.evaluate(requested.owner, evidence);
    switch (disposition) {
      case IdentityDisposition.identityMismatch:
        return SessionLockReason.identityMismatch;
      case IdentityDisposition.inactive:
        return SessionLockReason.inactive;
      case IdentityDisposition.organizationUnverified:
        return SessionLockReason.authorizationUnverified;
      case IdentityDisposition.firstLoginUnresolved:
        return SessionLockReason.firstLoginUnresolved;
      case IdentityDisposition.candidateOnly:
        break;
    }
    _view = const SessionView(phase: SessionPhase.awaitingEntitlement, reason: null);
    final profile = await _profile.profile(attempt, requested.owner);
    if (!_isCurrent(attempt)) return null;
    if (profile is! Ok<ProfileEntitlementFacts>) {
      return _failureReason((profile as Err<ProfileEntitlementFacts>).failure);
    }
    final facts = profile.value;
    final candidates = Set<TechnicianOperation>.unmodifiable(
      TechnicianOperation.values.where((operation) =>
          SyntheticEntitlementPolicy.evaluate(facts, requested, operation) ==
              EntitlementDecision.syntheticCandidateOnly),
    );
    if (!_isCurrent(attempt)) return null;
    if (candidates.isEmpty) return SessionLockReason.authorizationUnverified;
    final entitlement = await _entitlement.evaluate(
      attempt, requested.owner, evidence,
    );
    if (!_isCurrent(attempt)) return null;
    if (entitlement is! Ok<Set<WorkspaceIdentity>>) {
      return _failureReason((entitlement as Err<Set<WorkspaceIdentity>>).failure);
    }
    final allowed = Set<WorkspaceIdentity>.unmodifiable(entitlement.value);
    final partitions = <(String, String)>{};
    // Reject ambiguous epochs for the same org/group and any foreign owner;
    // exact requested scope is mandatory. These are fixture checks only.
    if (!allowed.contains(requested) || allowed.any((scope) =>
        scope.owner != requested.owner ||
        !partitions.add((scope.organizationId, scope.groupId)))) {
      return SessionLockReason.authorizationUnverified;
    }
    // A custom adapter collection can execute synchronous code during copy.
    // Never overwrite a closing state or call prepare after revocation.
    if (!_isCurrent(attempt)) return null;
    _view = const SessionView(phase: SessionPhase.awaitingResources, reason: null);
    final prepared = await _resources.prepare(attempt, requested);
    if (!_isCurrent(attempt)) return null;
    if (prepared is! Ok<void>) {
      return _failureReason((prepared as Err<void>).failure);
    }
    _operations = candidates;
    return null;
  }

  static SessionLockReason _failureReason(Failure failure) => switch (failure) {
    AuthenticationFailure() => SessionLockReason.authenticationRequired,
    InactiveAccountFailure() => SessionLockReason.inactive,
    AuthorizationFailure() => SessionLockReason.authorizationUnverified,
    SecurityFailure() || InvalidResponseFailure() => SessionLockReason.securityFailure,
    StorageFailure() => SessionLockReason.storageUnavailable,
    _ => SessionLockReason.profileUnavailable,
  };

  /// Invalidate private authority synchronously BEFORE any adapter callback.
  /// Multiple callers share the same close future. Revocation never implies
  /// that an already submitted operation was cancelled or rolled back.
  Future<SessionCleanupOutcome> invalidate(SessionLockReason reason) {
    final existing = _closing;
    if (existing != null) return existing;
    final attempt = _current;
    if (attempt == null) {
      return Future.value(SessionCleanupOutcome.closed);
    }
    final settled = <Future<void>>[
      if (_pending != null) _pending!.future,
      ..._reads.values.map((entry) => entry.future),
    ];
    final completion = Completer<SessionCleanupOutcome>();
    _closing = completion.future;
    _current = null;
    _scope = null;
    _operations = const {};
    _useStarted = false;
    _view = SessionView(phase: SessionPhase.closing, reason: reason);
    _leaseRestriction?.invalidate();
    _leaseRestriction = null;
    for (final signal in _reads.keys) {
      signal._cancel();
    }
    var revokeFailed = false;
    try {
      _resources.revoke(attempt, reason);
    } on Object {
      revokeFailed = true;
    }
    unawaited(_finishClose(attempt, settled, reason, revokeFailed, completion));
    return completion.future;
  }

  Future<void> _finishClose(
    SessionAttempt attempt,
    List<Future<void>> settled,
    SessionLockReason reason,
    bool revokeFailed,
    Completer<SessionCleanupOutcome> completion,
  ) async {
    var outcome = SessionCleanupOutcome.closeUnconfirmed;
    try {
      await Future.wait(settled);
      final observed = await _resources.drainAndClose(attempt);
      if (!revokeFailed) outcome = observed;
    } on Object {
      // Cleanup may be ambiguous. Never allow replacement ownership.
    }
    switch (outcome) {
      case SessionCleanupOutcome.closed:
        _view = SessionView(phase: SessionPhase.locked, reason: reason);
        _closing = null;
      case SessionCleanupOutcome.closedRequiresReview:
        _view = const SessionView(phase: SessionPhase.blocked,
            reason: SessionLockReason.reconciliationRequired);
      case SessionCleanupOutcome.closeUnconfirmed:
        _view = const SessionView(phase: SessionPhase.blocked,
            reason: SessionLockReason.cleanupFailed);
    }
    // On blocked outcomes keep the completed future as a sticky latch.
    // No clear/retry API; durable cross-process policy is not implemented.
    completion.complete(outcome);
  }
}
