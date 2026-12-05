import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/session/domain/session_models.dart';
import 'package:ottogo_fms_technician/core/session/domain/session_ports.dart';
import 'package:ottogo_fms_technician/core/session/domain/synthetic_session_coordinator.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';

WorkspaceIdentity scope({
  String account = 'synthetic-a',
  String group = 'group-a',
  String epoch = 'epoch-a',
  String base = 'https://session-fixture.example.invalid/api/',
}) => WorkspaceIdentity(
  owner: AccountStoreIdentity(
    environment: StorageEnvironment.development,
    apiBase: Uri.parse(base), accountId: account,
  ),
  organizationId: 'org-a', groupId: group, epoch: epoch,
);

final class _Fixture implements SyntheticIdentitySource,
    SessionEntitlementSource, SyntheticSessionResources {
  _Fixture() {
    coordinator = SyntheticSessionCoordinator(
      identity: this, entitlement: this, resources: this,
    );
  }

  late final SyntheticSessionCoordinator coordinator;
  WorkspaceIdentity selected = scope();
  final events = <String>[];
  late SessionAttempt attempt;
  Completer<Result<OnlineIdentityEvidence>>? identityGate;
  Completer<Result<Set<WorkspaceIdentity>>>? entitlementGate;
  Completer<Result<void>>? prepareGate;
  Completer<SessionCleanupOutcome>? closeGate;
  Result<OnlineIdentityEvidence>? identityResult;
  Set<WorkspaceIdentity>? allowed;
  Result<void> prepareResult = const Result.ok(null);
  SessionCleanupOutcome cleanup = SessionCleanupOutcome.closed;
  bool throwRevoke = false;
  bool throwDrain = false;
  void Function()? onRevoke;
  final identityEntered = Completer<void>();
  final entitlementEntered = Completer<void>();
  final prepareEntered = Completer<void>();
  final drainEntered = Completer<void>();

  OnlineIdentityEvidence get matching => OnlineIdentityEvidence(
    loginOwner: selected.owner, profileOwner: selected.owner,
    loginActive: true, profileActive: true, organizationActive: true,
    firstLogin: false,
  );

  @override
  Future<Result<OnlineIdentityEvidence>> check(SessionAttempt current) async {
    events.add('identity');
    attempt = current;
    if (!identityEntered.isCompleted) identityEntered.complete();
    return identityGate == null
        ? identityResult ?? Result.ok(matching) : await identityGate!.future;
  }

  @override
  Future<Result<Set<WorkspaceIdentity>>> evaluate(
    SessionAttempt current, AccountStoreIdentity expected,
    OnlineIdentityEvidence evidence,
  ) async {
    events.add('entitlement');
    expect(current, same(attempt));
    if (!entitlementEntered.isCompleted) entitlementEntered.complete();
    return entitlementGate == null
        ? Result.ok(allowed ?? {selected}) : await entitlementGate!.future;
  }

  @override
  Future<Result<void>> prepare(SessionAttempt current, WorkspaceIdentity scope) async {
    events.add('prepare');
    expect(current, same(attempt));
    expect(scope, selected);
    if (!prepareEntered.isCompleted) prepareEntered.complete();
    return prepareGate == null ? prepareResult : await prepareGate!.future;
  }

  @override
  void revoke(SessionAttempt current, SessionLockReason reason) {
    events.add('revoke');
    expect(current, same(attempt));
    onRevoke?.call();
    if (throwRevoke) throw StateError('synthetic revoke failure');
  }

  @override
  Future<SessionCleanupOutcome> drainAndClose(SessionAttempt current) async {
    events.add('drain');
    expect(current, same(attempt));
    if (!drainEntered.isCompleted) drainEntered.complete();
    if (throwDrain) throw StateError('synthetic drain failure');
    return closeGate == null ? cleanup : await closeGate!.future;
  }

  Future<SyntheticAdmissionOutcome> start() => coordinator.start(selected);
}

void main() {
  test('ordered candidate gates admit only exact synthetic scope', () async {
    final f = _Fixture();
    expect(f.coordinator.view.phase, SessionPhase.locked);
    expect(await f.start(), SyntheticAdmissionOutcome.simulatedActive);
    expect(f.events, ['identity', 'entitlement', 'prepare']);
    expect(f.coordinator.view.phase, SessionPhase.active);
    expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected), isTrue);
    expect(f.coordinator.mayExposeSynthetic(f.attempt, scope(epoch: 'other')), isFalse);
    expect(f.coordinator.mayExposeSynthetic(SessionAttempt(), f.selected), isFalse);
    expect(await f.start(), SyntheticAdmissionOutcome.busy);
    expect(await f.coordinator.invalidate(SessionLockReason.logout),
        SessionCleanupOutcome.closed);
  });

  test('nonfixture owner denied without invoking adapter', () async {
    final f = _Fixture()..selected = scope(base: 'https://real.example.invalid/api/');
    expect(await f.start(), SyntheticAdmissionOutcome.rejected);
    expect(f.events, isEmpty);
    expect(f.coordinator.view.phase, SessionPhase.locked);
  });

  test('identity mismatch closes before entitlement or resources', () async {
    final f = _Fixture();
    f.identityResult = Result.ok(OnlineIdentityEvidence(
      loginOwner: f.selected.owner, profileOwner: scope(account: 'synthetic-b').owner,
      loginActive: true, profileActive: true, organizationActive: true,
      firstLogin: false,
    ));
    expect(await f.start(), SyntheticAdmissionOutcome.rejected);
    expect(f.events, ['identity', 'revoke', 'drain']);
    expect(f.coordinator.view.reason, SessionLockReason.identityMismatch);
  });

  for (final kind in ['empty', 'foreign', 'ambiguous', 'wrongEpoch']) {
    test('entitlement $kind fails closed before resources', () async {
      final f = _Fixture();
      f.allowed = switch (kind) {
        'empty' => <WorkspaceIdentity>{},
        'foreign' => {f.selected, scope(account: 'synthetic-b')},
        'ambiguous' => {f.selected, scope(epoch: 'epoch-b')},
        _ => {scope(epoch: 'epoch-b')},
      };
      expect(await f.start(), SyntheticAdmissionOutcome.rejected);
      expect(f.events, ['identity', 'entitlement', 'revoke', 'drain']);
      expect(f.coordinator.view.reason, SessionLockReason.authorizationUnverified);
    });
  }

  test('resource failure closes and never exposes fixture data', () async {
    final f = _Fixture()..prepareResult = const Result.error(StorageFailure());
    expect(await f.start(), SyntheticAdmissionOutcome.rejected);
    expect(f.events, ['identity', 'entitlement', 'prepare', 'revoke', 'drain']);
    expect(f.coordinator.view.reason, SessionLockReason.storageUnavailable);
    expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected), isFalse);
  });

  for (final stage in ['identity', 'entitlement', 'prepare']) {
    test('logout during $stage discards late success and drains afterward', () async {
      final f = _Fixture();
      if (stage == 'identity') f.identityGate = Completer<Result<OnlineIdentityEvidence>>();
      if (stage == 'entitlement') f.entitlementGate = Completer<Result<Set<WorkspaceIdentity>>>();
      if (stage == 'prepare') f.prepareGate = Completer<Result<void>>();
      final admission = f.start();
      await switch (stage) {
        'identity' => f.identityEntered.future,
        'entitlement' => f.entitlementEntered.future,
        _ => f.prepareEntered.future,
      };
      final attempt = f.attempt;
      final close = f.coordinator.invalidate(SessionLockReason.logout);
      expect(f.coordinator.view.phase, SessionPhase.closing);
      expect(f.coordinator.mayExposeSynthetic(attempt, f.selected), isFalse);
      expect(f.events.last, 'revoke');
      expect(f.events, isNot(contains('drain')));
      expect(await f.start(), SyntheticAdmissionOutcome.busy);
      f.identityGate?.complete(Result.ok(f.matching));
      f.entitlementGate?.complete(Result.ok({f.selected}));
      f.prepareGate?.complete(const Result.ok(null));
      expect(await admission, SyntheticAdmissionOutcome.superseded);
      expect(await close, SessionCleanupOutcome.closed);
      expect(f.events.last, 'drain');
      expect(f.coordinator.view.phase, SessionPhase.locked);
      if (stage == 'identity') expect(f.events, isNot(contains('entitlement')));
      if (stage != 'prepare') expect(f.events, isNot(contains('prepare')));
    });
  }

  test('reentrant revoke sees hidden state and shared close future', () async {
    final f = _Fixture()..closeGate = Completer<SessionCleanupOutcome>();
    await f.start();
    Future<SessionCleanupOutcome>? nested;
    f.onRevoke = () {
      expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected), isFalse);
      nested = f.coordinator.invalidate(SessionLockReason.accountChanged);
    };
    final close = f.coordinator.invalidate(SessionLockReason.logout);
    expect(nested, same(close));
    await f.drainEntered.future;
    expect(await f.start(), SyntheticAdmissionOutcome.busy);
    f.closeGate!.complete(SessionCleanupOutcome.closed);
    expect(await close, SessionCleanupOutcome.closed);
    expect(f.events.where((e) => e == 'revoke'), hasLength(1));
    expect(f.events.where((e) => e == 'drain'), hasLength(1));
  });

  test('reentry and account switch mint different attempt identities', () async {
    final f = _Fixture();
    await f.start();
    final old = f.attempt;
    await f.coordinator.invalidate(SessionLockReason.logout);
    await f.start();
    expect(f.attempt, isNot(same(old)));
    expect(f.coordinator.mayExposeSynthetic(old, f.selected), isFalse);
    final second = f.attempt;
    await f.coordinator.invalidate(SessionLockReason.accountChanged);
    f.selected = scope(account: 'synthetic-b');
    expect(await f.start(), SyntheticAdmissionOutcome.simulatedActive);
    expect(f.coordinator.mayExposeSynthetic(second, f.selected), isFalse);
    expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected), isTrue);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  for (final kind in ['review', 'unconfirmed', 'throwRevoke', 'throwDrain']) {
    test('cleanup $kind blocks replacement even on repeated invalidation', () async {
      final f = _Fixture()
        ..cleanup = kind == 'review' ? SessionCleanupOutcome.closedRequiresReview
          : kind == 'unconfirmed' ? SessionCleanupOutcome.closeUnconfirmed
          : SessionCleanupOutcome.closed
        ..throwRevoke = kind == 'throwRevoke'
        ..throwDrain = kind == 'throwDrain';
      await f.start();
      final expected = kind == 'review' ? SessionCleanupOutcome.closedRequiresReview
          : SessionCleanupOutcome.closeUnconfirmed;
      final close = f.coordinator.invalidate(SessionLockReason.logout);
      expect(await close, expected);
      expect(f.coordinator.view.phase, SessionPhase.blocked);
      expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected), isFalse);
      expect(await f.start(), SyntheticAdmissionOutcome.rejected);
      expect(f.coordinator.invalidate(SessionLockReason.logout), same(close));
      expect(f.events.where((e) => e == 'drain'), hasLength(1));
    });
  }

  test('cancelled verification never leaves checking state or grants offline', () async {
    final f = _Fixture()..identityResult = const Result.error(CancelledFailure());
    expect(await f.start(), SyntheticAdmissionOutcome.rejected);
    expect(f.coordinator.view.phase, SessionPhase.locked);
    expect(OfflineAdmissionPolicy.evaluate(), OfflineAdmission.disabled);
  });
}
