import 'dart:async';
import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/session/domain/offline_lease.dart';
import 'package:ottogo_fms_technician/core/session/domain/profile_entitlement_facts.dart';
import 'package:ottogo_fms_technician/core/session/domain/session_fault_policy.dart';
import 'package:ottogo_fms_technician/core/session/domain/session_models.dart';
import 'package:ottogo_fms_technician/core/session/domain/session_ports.dart';
import 'package:ottogo_fms_technician/core/session/domain/synthetic_session_coordinator.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';
import 'package:ottogo_fms_technician/core/storage/domain/workspace_admission.dart';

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

final class _Fixture implements SyntheticIdentitySource, SyntheticProfileSource,
    SessionEntitlementSource, SyntheticSessionResources {
  _Fixture() {
    coordinator = SyntheticSessionCoordinator(
      identity: this, profile: this, entitlement: this, resources: this,
    );
  }

  late final SyntheticSessionCoordinator coordinator;
  WorkspaceIdentity selected = scope();
  final events = <String>[];
  late SessionAttempt attempt;
  Completer<Result<OnlineIdentityEvidence>>? identityGate;
  Completer<Result<ProfileEntitlementFacts>>? profileGate;
  ProfileEntitlementFacts? profileOverride;
  final profileEntered = Completer<void>();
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

  ProfileEntitlementFacts facts({
    bool vehicle = true,
    bool gps = false,
    AccountStoreIdentity? owner,
    String nestedOrg = 'org-a',
  }) => ProfileEntitlementFacts(
    owner: owner ?? selected.owner,
    accountActive: true, firstLogin: false,
    organizationId: 'org-a', nestedOrganizationId: nestedOrg,
    organizationActive: true, userType: 'SYNTHETIC_TECHNICIAN',
    orgRole: 'fixture-role',
    modules: [
      if (vehicle) const ProfileModuleFact(
        key: 'fixture.vehicle.read', active: true, granted: true,
        packageKey: 'fixture.inventory', action: 'read',
      ),
      if (gps) const ProfileModuleFact(
        key: 'fixture.gps.read', active: true, granted: true,
        packageKey: 'fixture.inventory', action: 'read',
      ),
    ],
    groups: const [
      ProfileGroupFact(id: 'group-a', organizationId: 'org-a', active: true),
    ],
  );

  @override
  Future<Result<ProfileEntitlementFacts>> profile(
    SessionAttempt current, AccountStoreIdentity expected,
  ) async {
    events.add('profile');
    expect(current, same(attempt));
    expect(expected, selected.owner);
    if (!profileEntered.isCompleted) profileEntered.complete();
    return profileGate == null
        ? Result.ok(profileOverride ?? facts()) : await profileGate!.future;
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

/// Adversarial fixture: trigger synchronous invalidation during collection copy.
final class _ReentrantSet extends SetBase<WorkspaceIdentity> {
  _ReentrantSet(this._inner, this._onRead);
  final Set<WorkspaceIdentity> _inner;
  final void Function() _onRead;
  @override
  Iterator<WorkspaceIdentity> get iterator {
    _onRead();
    return _inner.iterator;
  }
  @override
  int get length {
    _onRead();
    return _inner.length;
  }
  @override
  bool add(WorkspaceIdentity value) => _inner.add(value);
  @override
  bool contains(Object? element) => _inner.contains(element);
  @override
  WorkspaceIdentity? lookup(Object? element) => _inner.lookup(element);
  @override
  bool remove(Object? value) => _inner.remove(value);
  @override
  Set<WorkspaceIdentity> toSet() {
    _onRead();
    return _inner.toSet();
  }
}

final class _LeaseFixture {
  _LeaseFixture(this.scope);
  final WorkspaceIdentity scope;
  final anchor = DateTime.utc(2026, 1, 1);
  final continuity = ClockContinuity();

  LeaseClockSample sample(int seconds) => LeaseClockSample(
    utc: anchor.add(Duration(seconds: seconds)),
    elapsed: Duration(seconds: seconds),
    continuity: continuity,
  );

  OfflineLeaseBinding get binding => OfflineLeaseBinding(
    scope: scope, storeId: StoreId('a' * 32),
    installationId: 'synthetic-installation',
    policyRevision: 'fixture-policy-v1',
  );

  bool restrict(_Fixture f, {OfflineLeaseBinding? expected}) =>
      f.coordinator.restrictWithFixtureLease(
        f.attempt, f.selected,
        lease: OfflineLeaseFacts(
          binding: binding, verifiedAt: sample(0),
          expiresAt: anchor.add(const Duration(seconds: 60)),
        ),
        expected: expected ?? binding,
        fixtureMaximum: const Duration(seconds: 60),
        now: sample(1),
      );
}

void main() {
  test('ordered candidate gates admit only exact synthetic scope', () async {
    final f = _Fixture();
    expect(f.coordinator.view.phase, SessionPhase.locked);
    expect(await f.start(), SyntheticAdmissionOutcome.simulatedActive);
    expect(f.events, ['identity', 'profile', 'entitlement', 'prepare']);
    expect(f.coordinator.view.phase, SessionPhase.active);
    expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected, operation: TechnicianOperation.vehicleRead), isTrue);
    expect(f.coordinator.mayExposeSynthetic(f.attempt, scope(epoch: 'other'), operation: TechnicianOperation.vehicleRead), isFalse);
    expect(f.coordinator.mayExposeSynthetic(SessionAttempt(), f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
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
      expect(f.events, ['identity', 'profile', 'entitlement', 'revoke', 'drain']);
      expect(f.coordinator.view.reason, SessionLockReason.authorizationUnverified);
    });
  }

  test('resource failure closes and never exposes fixture data', () async {
    final f = _Fixture()..prepareResult = const Result.error(StorageFailure());
    expect(await f.start(), SyntheticAdmissionOutcome.rejected);
    expect(f.events, ['identity', 'profile', 'entitlement', 'prepare', 'revoke', 'drain']);
    expect(f.coordinator.view.reason, SessionLockReason.storageUnavailable);
    expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
  });

  for (final stage in ['identity', 'profile', 'entitlement', 'prepare']) {
    test('logout during $stage discards late success and drains afterward', () async {
      final f = _Fixture();
      if (stage == 'identity') f.identityGate = Completer<Result<OnlineIdentityEvidence>>();
      if (stage == 'profile') f.profileGate = Completer<Result<ProfileEntitlementFacts>>();
      if (stage == 'entitlement') f.entitlementGate = Completer<Result<Set<WorkspaceIdentity>>>();
      if (stage == 'prepare') f.prepareGate = Completer<Result<void>>();
      final admission = f.start();
      await switch (stage) {
        'identity' => f.identityEntered.future,
        'profile' => f.profileEntered.future,
        'entitlement' => f.entitlementEntered.future,
        _ => f.prepareEntered.future,
      };
      final attempt = f.attempt;
      final close = f.coordinator.invalidate(SessionLockReason.logout);
      expect(f.coordinator.view.phase, SessionPhase.closing);
      expect(f.coordinator.mayExposeSynthetic(attempt, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
      expect(f.events.last, 'revoke');
      expect(f.events, isNot(contains('drain')));
      expect(await f.start(), SyntheticAdmissionOutcome.busy);
      f.identityGate?.complete(Result.ok(f.matching));
      f.profileGate?.complete(Result.ok(f.facts()));
      f.entitlementGate?.complete(Result.ok({f.selected}));
      f.prepareGate?.complete(const Result.ok(null));
      expect(await admission, SyntheticAdmissionOutcome.superseded);
      expect(await close, SessionCleanupOutcome.closed);
      expect(f.events.last, 'drain');
      expect(f.coordinator.view.phase, SessionPhase.locked);
      if (stage == 'identity') expect(f.events, isNot(contains('profile')));
      if (stage == 'identity' || stage == 'profile') {
        expect(f.events, isNot(contains('entitlement')));
      }
      if (stage != 'prepare') expect(f.events, isNot(contains('prepare')));
    });
  }

  test('reentrant revoke sees hidden state and shared close future', () async {
    final f = _Fixture()..closeGate = Completer<SessionCleanupOutcome>();
    await f.start();
    Future<SessionCleanupOutcome>? nested;
    f.onRevoke = () {
      expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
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
    expect(f.coordinator.mayExposeSynthetic(old, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
    final second = f.attempt;
    await f.coordinator.invalidate(SessionLockReason.accountChanged);
    f.selected = scope(account: 'synthetic-b');
    expect(await f.start(), SyntheticAdmissionOutcome.simulatedActive);
    expect(f.coordinator.mayExposeSynthetic(second, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
    expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected, operation: TechnicianOperation.vehicleRead), isTrue);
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
      expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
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

  test('staged read is denied before admission and for foreign scope', () async {
    final f = _Fixture();
    var called = false;
    Future<Result<int>> read(SyntheticReadCancellation signal) async {
      called = true;
      return const Result.ok(1);
    }
    expect(await f.coordinator.stageSyntheticRead(
      SessionAttempt(), f.selected, read, operation: TechnicianOperation.vehicleRead), isA<Err<int>>());
    await f.start();
    expect(await f.coordinator.stageSyntheticRead(
      f.attempt, scope(epoch: 'other'), read, operation: TechnicianOperation.vehicleRead), isA<Err<int>>());
    expect(called, isFalse);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  test('staged success is visible only while exact attempt remains active', () async {
    final f = _Fixture();
    await f.start();
    final old = f.attempt;
    final result = await f.coordinator.stageSyntheticRead<int>(
      old, f.selected, (signal) async {
        expect(signal.isCancelled, isFalse);
        return const Result.ok(7);
      }, operation: TechnicianOperation.vehicleRead,
    );
    expect((result as Ok<int>).value, 7);
    expect(f.coordinator.mayExposeSynthetic(old, f.selected, operation: TechnicianOperation.vehicleRead), isTrue);
    await f.coordinator.invalidate(SessionLockReason.logout);
    await f.start();
    expect(f.coordinator.mayExposeSynthetic(old, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  test('logout cancels two reads synchronously and waits for both settlements', () async {
    final f = _Fixture();
    await f.start();
    final gates = List.generate(2, (_) => Completer<Result<int>>());
    final signals = <SyntheticReadCancellation>[];
    final reads = gates.map((gate) => f.coordinator.stageSyntheticRead<int>(
      f.attempt, f.selected, (signal) {
        signals.add(signal);
        return gate.future;
      }, operation: TechnicianOperation.vehicleRead,
    )).toList();
    expect(signals, hasLength(2));
    f.onRevoke = () {
      expect(signals.every((signal) => signal.isCancelled), isTrue);
      expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
    };
    final close = f.coordinator.invalidate(SessionLockReason.logout);
    await Future.wait(signals.map((signal) => signal.whenCancelled));
    expect(await f.start(), SyntheticAdmissionOutcome.busy);
    gates.first.complete(const Result.ok(7));
    expect((await reads.first as Err<int>).failure, const CancelledFailure());
    expect(f.events, isNot(contains('drain')));
    gates.last.complete(const Result.error(SecurityFailure()));
    expect((await reads.last as Err<int>).failure, const CancelledFailure());
    expect(await close, SessionCleanupOutcome.closed);
    expect(f.events.where((event) => event == 'drain'), hasLength(1));
  });

  test('stale and foreign faults cannot close a replacement session', () async {
    final f = _Fixture();
    await f.start();
    final old = f.attempt;
    await f.coordinator.invalidate(SessionLockReason.logout);
    await f.start();
    expect(f.coordinator.reportSyntheticFault(
      old, f.selected, const SecurityFailure(),
      SessionFaultContext.scopedResource), isFalse);
    expect(f.coordinator.reportSyntheticFault(
      f.attempt, scope(epoch: 'other'), const AuthenticationFailure(),
      SessionFaultContext.profileVerification), isFalse);
    expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected, operation: TechnicianOperation.vehicleRead), isTrue);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  for (final failure in <Failure>[
    const AuthenticationFailure(), const InactiveAccountFailure(),
    const AuthorizationFailure(), const NetworkFailure(),
    const SecurityFailure(), const InvalidResponseFailure(),
  ]) {
    test('current ${failure.code.value} fault hides and drains selected scope', () async {
      final f = _Fixture();
      await f.start();
      expect(f.coordinator.reportSyntheticFault(
        f.attempt, f.selected, failure, SessionFaultContext.scopedResource),
        isTrue);
      expect(f.coordinator.view.phase, SessionPhase.closing);
      expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
      expect(await f.coordinator.invalidate(SessionLockReason.logout),
          SessionCleanupOutcome.closed);
      expect(f.events.where((event) => event == 'drain'), hasLength(1));
    });
  }

  test('cancelled read does not invalidate current active attempt', () async {
    final f = _Fixture();
    await f.start();
    final result = await f.coordinator.stageSyntheticRead<int>(
      f.attempt, f.selected, (_) async => const Result.error(CancelledFailure()), operation: TechnicianOperation.vehicleRead,
    );
    expect((result as Err<int>).failure, const CancelledFailure());
    expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected, operation: TechnicianOperation.vehicleRead), isTrue);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  test('thrown read fault is sanitized and closes without self-deadlock', () async {
    final f = _Fixture();
    await f.start();
    final result = await f.coordinator.stageSyntheticRead<int>(
      f.attempt, f.selected, (_) async => throw StateError('synthetic secret'), operation: TechnicianOperation.vehicleRead,
    );
    expect((result as Err<int>).failure, const SecurityFailure());
    expect(await f.coordinator.invalidate(SessionLockReason.logout),
        SessionCleanupOutcome.closed);
    expect(f.events.where((event) => event == 'drain'), hasLength(1));
  });

  test('lease expiry hides active projection and cannot be renewed', () async {
    final f = _Fixture();
    await f.start();
    final lease = _LeaseFixture(f.selected);
    expect(lease.restrict(f), isTrue);
    expect(lease.restrict(f), isFalse);
    expect(f.coordinator.mayExposeSynthetic(
      f.attempt, f.selected, now: lease.sample(59), operation: TechnicianOperation.vehicleRead), isTrue);
    expect(f.coordinator.mayExposeSynthetic(
      f.attempt, f.selected, now: lease.sample(60), operation: TechnicianOperation.vehicleRead), isFalse);
    expect(f.coordinator.view.reason, SessionLockReason.leaseExpired);
    expect(await f.coordinator.invalidate(SessionLockReason.logout),
        SessionCleanupOutcome.closed);
    expect(OfflineAdmissionPolicy.evaluate(), OfflineAdmission.disabled);
  });

  test('bound lease requires clock evidence for every publication', () async {
    final f = _Fixture();
    await f.start();
    final lease = _LeaseFixture(f.selected);
    expect(lease.restrict(f), isTrue);
    expect(f.coordinator.mayExposeSynthetic(f.attempt, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
    expect(f.coordinator.view.reason, SessionLockReason.securityFailure);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  test('expiry during staged read suppresses late result and drains', () async {
    final f = _Fixture();
    await f.start();
    final lease = _LeaseFixture(f.selected);
    expect(lease.restrict(f), isTrue);
    var seconds = 2;
    final gate = Completer<Result<int>>();
    final pending = f.coordinator.stageSyntheticRead<int>(
      f.attempt, f.selected, (_) => gate.future,
      clock: () => lease.sample(seconds), operation: TechnicianOperation.vehicleRead,
    );
    seconds = 60;
    gate.complete(const Result.ok(7));
    expect((await pending as Err<int>).failure, const CancelledFailure());
    expect(await f.coordinator.invalidate(SessionLockReason.logout),
        SessionCleanupOutcome.closed);
    expect(f.coordinator.view.reason, SessionLockReason.leaseExpired);
  });

  test('wrong lease scope closes current attempt without exposing data', () async {
    final f = _Fixture();
    await f.start();
    final lease = _LeaseFixture(f.selected);
    expect(lease.restrict(f, expected: _LeaseFixture(scope(epoch: 'other')).binding),
        isFalse);
    expect(f.coordinator.view.reason, SessionLockReason.securityFailure);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  test('operation snapshot admits vehicle only, never GPS or mutations', () async {
    final f = _Fixture();
    await f.start();
    var invoked = 0;
    Future<Result<int>> read(SyntheticReadCancellation signal) async {
      invoked++;
      return const Result.ok(7);
    }
    for (final operation in TechnicianOperation.values) {
      final allowed = operation == TechnicianOperation.vehicleRead;
      expect(f.coordinator.mayExposeSynthetic(
        f.attempt, f.selected, operation: operation), allowed);
      final result = await f.coordinator.stageSyntheticRead<int>(
        f.attempt, f.selected, read, operation: operation,
      );
      expect(result, allowed ? isA<Ok<int>>() : isA<Err<int>>());
    }
    expect(invoked, 1);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  test('scope-only entitlement cannot substitute for missing module grant', () async {
    final f = _Fixture();
    f.profileOverride = f.facts(vehicle: false);
    expect(await f.start(), SyntheticAdmissionOutcome.rejected);
    expect(f.events, ['identity', 'profile', 'revoke', 'drain']);
    expect(f.coordinator.view.reason, SessionLockReason.authorizationUnverified);
  });

  test('conflicting organization profile fails before resource preparation', () async {
    final f = _Fixture();
    f.profileOverride = f.facts(nestedOrg: 'org-b');
    expect(await f.start(), SyntheticAdmissionOutcome.rejected);
    expect(f.events, ['identity', 'profile', 'revoke', 'drain']);
  });

  test('foreign account facts cannot qualify even with matching scope adapter', () async {
    final f = _Fixture();
    f.profileOverride = f.facts(owner: scope(account: 'synthetic-b').owner);
    expect(await f.start(), SyntheticAdmissionOutcome.rejected);
    expect(f.events, ['identity', 'profile', 'revoke', 'drain']);
  });

  test('logout during profile evaluation discards late grants', () async {
    final f = _Fixture()..profileGate = Completer<Result<ProfileEntitlementFacts>>();
    final admission = f.start();
    await f.profileEntered.future;
    final close = f.coordinator.invalidate(SessionLockReason.logout);
    expect(await f.start(), SyntheticAdmissionOutcome.busy);
    f.profileGate!.complete(Result.ok(f.facts(gps: true)));
    expect(await admission, SyntheticAdmissionOutcome.superseded);
    expect(await close, SessionCleanupOutcome.closed);
    expect(f.events, ['identity', 'profile', 'revoke', 'drain']);
    expect(f.coordinator.mayExposeSynthetic(
      f.attempt, f.selected, operation: TechnicianOperation.gpsRead), isFalse);
  });

  test('new attempt recomputes operation set and discards previous grants', () async {
    final f = _Fixture();
    await f.start();
    final previous = f.attempt;
    await f.coordinator.invalidate(SessionLockReason.logout);
    f.profileOverride = f.facts(vehicle: false, gps: true);
    expect(await f.start(), SyntheticAdmissionOutcome.simulatedActive);
    expect(f.coordinator.mayExposeSynthetic(
      f.attempt, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
    expect(f.coordinator.mayExposeSynthetic(
      f.attempt, f.selected, operation: TechnicianOperation.gpsRead), isTrue);
    expect(f.coordinator.mayExposeSynthetic(
      previous, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  test('lease restriction cannot expand operation snapshot', () async {
    final f = _Fixture();
    await f.start();
    final lease = _LeaseFixture(f.selected);
    expect(lease.restrict(f), isTrue);
    expect(f.coordinator.mayExposeSynthetic(
      f.attempt, f.selected, operation: TechnicianOperation.gpsRead,
      now: lease.sample(2)), isFalse);
    expect(f.coordinator.mayExposeSynthetic(
      f.attempt, f.selected, operation: TechnicianOperation.vehicleRead,
      now: lease.sample(2)), isTrue);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  test('operational and offline policies remain denied after synthetic admission', () async {
    final f = _Fixture();
    await f.start();
    for (final operation in TechnicianOperation.values) {
      expect(OperationalEntitlementPolicy.evaluate(
        f.facts(gps: true), f.selected, operation), EntitlementDecision.denied);
    }
    expect(OfflineAdmissionPolicy.evaluate(), OfflineAdmission.disabled);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  test('clock callback invalidation prevents read callback entry', () async {
    final f = _Fixture();
    await f.start();
    final lease = _LeaseFixture(f.selected);
    expect(lease.restrict(f), isTrue);
    Future<SessionCleanupOutcome>? close;
    var called = false;
    final result = await f.coordinator.stageSyntheticRead<int>(
      f.attempt, f.selected, (_) async {
        called = true;
        return const Result.ok(7);
      },
      operation: TechnicianOperation.vehicleRead,
      clock: () {
        close = f.coordinator.invalidate(SessionLockReason.logout);
        return lease.sample(2);
      },
    );
    expect(result, isA<Err<int>>());
    expect(called, isFalse);
    expect(await close, SessionCleanupOutcome.closed);
  });

  test('invalidation while copying entitlement cannot start resource preparation', () async {
    final f = _Fixture();
    Future<SessionCleanupOutcome>? close;
    f.allowed = _ReentrantSet({f.selected}, () {
      close ??= f.coordinator.invalidate(SessionLockReason.logout);
    });
    expect(await f.start(), SyntheticAdmissionOutcome.superseded);
    expect(close, isNotNull);
    expect(await close, SessionCleanupOutcome.closed);
    expect(f.events, ['identity', 'profile', 'entitlement', 'revoke', 'drain']);
    expect(f.coordinator.view.phase, SessionPhase.locked);
  });

  test('fake revoke invalidates storage ticket before replacement admission', () async {
    final f = _Fixture();
    final admission = WorkspaceAdmission();
    await f.start();
    final oldAttempt = f.attempt;
    final oldTicket = admission.activate(f.selected);
    final gate = Completer<Result<int>>();
    f.onRevoke = admission.invalidate;
    final staged = f.coordinator.stageSyntheticRead<int>(
      oldAttempt, f.selected,
      (_) => admission.stageRead(oldTicket, f.selected, () => gate.future),
      operation: TechnicianOperation.vehicleRead,
    );
    final close = f.coordinator.invalidate(SessionLockReason.logout);
    expect(admission.accepts(oldTicket, f.selected), isFalse);
    expect(await f.start(), SyntheticAdmissionOutcome.busy);
    gate.complete(const Result.ok(7));
    expect((await staged as Err<int>).failure, const CancelledFailure());
    expect(await close, SessionCleanupOutcome.closed);
    expect(await f.start(), SyntheticAdmissionOutcome.simulatedActive);
    final newTicket = admission.activate(f.selected);
    expect(admission.accepts(newTicket, f.selected), isTrue);
    expect(admission.accepts(oldTicket, f.selected), isFalse);
    expect(f.coordinator.mayExposeSynthetic(
      oldAttempt, f.selected, operation: TechnicianOperation.vehicleRead), isFalse);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });

  test('first lease restriction after completed read closes unrestricted attempt', () async {
    final f = _Fixture();
    expect(await f.start(), SyntheticAdmissionOutcome.simulatedActive);
    final result = await f.coordinator.stageSyntheticRead<int>(
      f.attempt, f.selected, (_) async => const Result.ok(7),
      operation: TechnicianOperation.vehicleRead,
    );
    expect(result, isA<Ok<int>>());
    expect(_LeaseFixture(f.selected).restrict(f), isFalse);
    expect(f.coordinator.view.phase, SessionPhase.closing);
    expect(f.coordinator.view.reason, SessionLockReason.securityFailure);
    expect(await f.coordinator.invalidate(SessionLockReason.logout),
        SessionCleanupOutcome.closed);
  });

  test('first lease restriction during pending read cancels and drains', () async {
    final f = _Fixture();
    expect(await f.start(), SyntheticAdmissionOutcome.simulatedActive);
    final pending = Completer<Result<int>>();
    late SyntheticReadCancellation signal;
    final read = f.coordinator.stageSyntheticRead<int>(
      f.attempt, f.selected, (value) {
        signal = value;
        return pending.future;
      }, operation: TechnicianOperation.vehicleRead,
    );
    expect(_LeaseFixture(f.selected).restrict(f), isFalse);
    expect(signal.isCancelled, isTrue);
    final close = f.coordinator.invalidate(SessionLockReason.logout);
    expect(await f.start(), SyntheticAdmissionOutcome.busy);
    expect(f.events, isNot(contains('drain')));
    pending.complete(const Result.ok(7));
    expect((await read as Err<int>).failure, const CancelledFailure());
    expect(await close, SessionCleanupOutcome.closed);
  });

  test('first lease restriction after successful visibility check closes attempt', () async {
    final f = _Fixture();
    expect(await f.start(), SyntheticAdmissionOutcome.simulatedActive);
    expect(f.coordinator.mayExposeSynthetic(
      f.attempt, f.selected, operation: TechnicianOperation.vehicleRead,
    ), isTrue);
    expect(_LeaseFixture(f.selected).restrict(f), isFalse);
    expect(f.coordinator.view.reason, SessionLockReason.securityFailure);
    expect(await f.coordinator.invalidate(SessionLockReason.logout),
        SessionCleanupOutcome.closed);
  });

  test('new attempt permits initial lease restriction before first use', () async {
    final f = _Fixture();
    expect(await f.start(), SyntheticAdmissionOutcome.simulatedActive);
    expect(f.coordinator.mayExposeSynthetic(
      f.attempt, f.selected, operation: TechnicianOperation.vehicleRead,
    ), isTrue);
    expect(await f.coordinator.invalidate(SessionLockReason.logout),
        SessionCleanupOutcome.closed);
    expect(await f.start(), SyntheticAdmissionOutcome.simulatedActive);
    final lease = _LeaseFixture(f.selected);
    expect(lease.restrict(f), isTrue);
    expect(f.coordinator.mayExposeSynthetic(
      f.attempt, f.selected, operation: TechnicianOperation.vehicleRead,
      now: lease.sample(2),
    ), isTrue);
    await f.coordinator.invalidate(SessionLockReason.logout);
  });
}
