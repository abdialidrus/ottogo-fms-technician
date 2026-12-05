import 'dart:async';

import '../../domain/failure/failure.dart';
import '../../domain/result/result.dart';
import '../../storage/domain/storage_identity.dart';
import 'session_models.dart';
import 'session_ports.dart';

enum SyntheticAdmissionOutcome { simulatedActive, rejected, superseded, busy }

/// Test rehearsal only. Never obtain credentials or call a network endpoint.
abstract interface class SyntheticIdentitySource {
  Future<Result<OnlineIdentityEvidence>> check(SessionAttempt attempt);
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
    required SessionEntitlementSource entitlement,
    required SyntheticSessionResources resources,
  }) : _identity = identity,
       _entitlement = entitlement,
       _resources = resources;

  final SyntheticIdentitySource _identity;
  final SessionEntitlementSource _entitlement;
  final SyntheticSessionResources _resources;

  SessionView _view = const SessionView.initial();
  SessionAttempt? _current;
  WorkspaceIdentity? _scope;
  Completer<void>? _pending;
  Future<SessionCleanupOutcome>? _closing;

  SessionView get view => _view;

  bool mayExposeSynthetic(SessionAttempt attempt, WorkspaceIdentity scope) =>
      _view.phase == SessionPhase.active &&
      identical(_current, attempt) && _scope == scope;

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
    _view = const SessionView(phase: SessionPhase.awaitingResources, reason: null);
    final prepared = await _resources.prepare(attempt, requested);
    if (!_isCurrent(attempt)) return null;
    if (prepared is! Ok<void>) {
      return _failureReason((prepared as Err<void>).failure);
    }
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
    final settled = _pending?.future;
    final completion = Completer<SessionCleanupOutcome>();
    _closing = completion.future;
    _current = null;
    _scope = null;
    _view = SessionView(phase: SessionPhase.closing, reason: reason);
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
    Future<void>? settled,
    SessionLockReason reason,
    bool revokeFailed,
    Completer<SessionCleanupOutcome> completion,
  ) async {
    var outcome = SessionCleanupOutcome.closeUnconfirmed;
    try {
      await settled;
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
