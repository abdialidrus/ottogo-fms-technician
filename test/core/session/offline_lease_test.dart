import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/session/domain/offline_lease.dart';
import 'package:ottogo_fms_technician/core/session/domain/session_ports.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';
import 'package:ottogo_fms_technician/core/storage/domain/store_lifecycle_models.dart';

OfflineLeaseBinding binding({
  String account = 'synthetic-a',
  String base = 'https://session-fixture.example.invalid/api/',
  StorageEnvironment environment = StorageEnvironment.development,
  String org = 'org-a',
  String group = 'group-a',
  String epoch = 'epoch-a',
  String store = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  String installation = 'synthetic-installation',
  String policy = 'fixture-policy-v1',
}) => OfflineLeaseBinding(
  scope: WorkspaceIdentity(
    owner: AccountStoreIdentity(
      environment: environment, apiBase: Uri.parse(base), accountId: account,
    ),
    organizationId: org, groupId: group, epoch: epoch,
  ),
  storeId: StoreId(store), installationId: installation,
  policyRevision: policy,
);

final class _Fixture {
  final start = DateTime.utc(2026, 1, 1);
  final continuity = ClockContinuity();

  LeaseClockSample sample(int seconds, {
    int? wallSeconds, ClockContinuity? clock,
  }) => LeaseClockSample(
    utc: start.add(Duration(seconds: wallSeconds ?? seconds)),
    elapsed: Duration(seconds: seconds),
    continuity: clock ?? continuity,
  );

  SyntheticOfflineUnlockGate gate({
    OfflineLeaseBinding? expected,
    OfflineLeaseBinding? observed,
    int expires = 60,
    int maximum = 60,
    LeaseClockSample? anchor,
    DateTime? deadline,
  }) => SyntheticOfflineUnlockGate(
    lease: OfflineLeaseFacts(
      binding: observed ?? binding(),
      verifiedAt: anchor ?? sample(0),
      expiresAt: deadline ?? start.add(Duration(seconds: expires)),
    ),
    expected: expected ?? binding(),
    fixtureMaximum: Duration(seconds: maximum),
  );
}

void main() {
  const candidate = OfflineUnlockDecision.syntheticCandidateOnly;
  const denied = OfflineUnlockDecision.denied;

  test('matching fixture produces candidate only; operational restore disabled', () {
    final f = _Fixture();
    final gate = f.gate();
    expect(gate.inspect(f.sample(1)), candidate);
    final challenge = gate.begin(f.sample(2))!;
    expect(gate.complete(challenge, LocalUnlockOutcome.verified, f.sample(3)),
        candidate);
    expect(OfflineAdmissionPolicy.evaluate(), OfflineAdmission.disabled);
    expect(binding().toString(), 'OfflineLeaseBinding(redacted)');
  });

  test('wall and monotonic expiry boundary fails closed', () {
    final f = _Fixture();
    final gate = f.gate();
    expect(gate.inspect(f.sample(59)), candidate);
    expect(gate.inspect(f.sample(60)), OfflineUnlockDecision.expired);
    expect(gate.inspect(f.sample(59)), denied);
    expect(gate.begin(f.sample(1)), isNull);
  });

  test('wall jump forward cannot extend original deadline', () {
    final f = _Fixture();
    final gate = f.gate();
    expect(gate.inspect(f.sample(1, wallSeconds: 60)),
        OfflineUnlockDecision.expired);
    expect(gate.inspect(f.sample(2)), denied);
  });

  test('rollback below last wall sample permanently blocks fixture', () {
    final f = _Fixture();
    final gate = f.gate();
    expect(gate.inspect(f.sample(5)), candidate);
    expect(gate.inspect(f.sample(6, wallSeconds: 4)),
        OfflineUnlockDecision.clockUntrusted);
    expect(gate.inspect(f.sample(7)), denied);
  });

  test('wall advancing less than elapsed delta fails closed', () {
    final f = _Fixture();
    final gate = f.gate();
    expect(gate.inspect(f.sample(5)), candidate);
    expect(gate.inspect(f.sample(7, wallSeconds: 6)),
        OfflineUnlockDecision.clockUntrusted);
  });

  test('monotonic regression or discontinuity fails closed', () {
    final f = _Fixture();
    final regression = f.gate();
    expect(regression.inspect(f.sample(5)), candidate);
    expect(regression.inspect(f.sample(4, wallSeconds: 6)),
        OfflineUnlockDecision.clockUntrusted);
    final restart = f.gate();
    expect(restart.inspect(f.sample(1, clock: ClockContinuity())),
        OfflineUnlockDecision.clockUntrusted);
    expect(restart.inspect(f.sample(2)), denied);
  });

  test('invalid lease bounds and clock representations are rejected', () {
    final f = _Fixture();
    for (final gate in [
      f.gate(expires: 0), f.gate(expires: -1), f.gate(expires: 61),
      f.gate(maximum: 0), f.gate(maximum: -1),
      f.gate(anchor: f.sample(-1)),
      f.gate(deadline: f.start.add(const Duration(seconds: 60)).toLocal()),
    ]) {
      expect(gate.inspect(f.sample(1)), OfflineUnlockDecision.invalidLease);
    }
    final gate = f.gate();
    expect(gate.inspect(LeaseClockSample(
      utc: f.start.toLocal(), elapsed: Duration.zero,
      continuity: f.continuity,
    )), OfflineUnlockDecision.clockUntrusted);
  });

  test('all binding dimensions must match exactly', () {
    final f = _Fixture();
    for (final other in [
      binding(account: 'synthetic-b'),
      binding(base: 'https://other.example.invalid/api/'),
      binding(environment: StorageEnvironment.staging),
      binding(org: 'org-b'), binding(group: 'group-b'),
      binding(epoch: 'epoch-b'), binding(store: 'b' * 32),
      binding(installation: 'other-installation'),
      binding(policy: 'fixture-policy-v2'),
    ]) {
      expect(f.gate(expected: other).inspect(f.sample(1)),
          OfflineUnlockDecision.bindingMismatch);
    }
  });

  test('self-consistent nonfixture identity is still denied', () {
    final f = _Fixture();
    final other = binding(base: 'https://other.example.invalid/api/');
    expect(f.gate(expected: other, observed: other).inspect(f.sample(1)),
        OfflineUnlockDecision.bindingMismatch);
  });

  test('one outstanding challenge and one-use completion', () {
    final f = _Fixture();
    final gate = f.gate();
    final challenge = gate.begin(f.sample(1))!;
    expect(gate.begin(f.sample(2)), isNull);
    expect(gate.complete(challenge, LocalUnlockOutcome.verified, f.sample(3)),
        candidate);
    expect(gate.complete(challenge, LocalUnlockOutcome.verified, f.sample(4)),
        denied);
    final next = gate.begin(f.sample(5))!;
    expect(next, isNot(same(challenge)));
  });

  test('foreign challenge cannot consume or satisfy current prompt', () {
    final f = _Fixture();
    final gate = f.gate();
    final current = gate.begin(f.sample(1))!;
    final foreign = f.gate().begin(f.sample(1))!;
    expect(gate.complete(foreign, LocalUnlockOutcome.verified, f.sample(2)),
        denied);
    expect(gate.complete(current, LocalUnlockOutcome.verified, f.sample(3)),
        candidate);
  });

  test('rejected cancelled or unavailable unlock consumes challenge', () {
    final f = _Fixture();
    for (final outcome in [
      LocalUnlockOutcome.rejected, LocalUnlockOutcome.cancelled,
      LocalUnlockOutcome.unavailable,
    ]) {
      final gate = f.gate();
      final challenge = gate.begin(f.sample(1))!;
      expect(gate.complete(challenge, outcome, f.sample(2)), denied);
      expect(gate.complete(challenge, LocalUnlockOutcome.verified, f.sample(3)),
          denied);
    }
  });

  test('expiry during local prompt discards even verified outcome', () {
    final f = _Fixture();
    final gate = f.gate();
    final challenge = gate.begin(f.sample(59))!;
    expect(gate.complete(challenge, LocalUnlockOutcome.verified, f.sample(60)),
        OfflineUnlockDecision.expired);
    expect(gate.begin(f.sample(59)), isNull);
  });

  test('invalidation before prompt completion prevents resurrection', () {
    final f = _Fixture();
    final gate = f.gate();
    final challenge = gate.begin(f.sample(1))!;
    gate.invalidate();
    expect(gate.complete(challenge, LocalUnlockOutcome.verified, f.sample(2)),
        denied);
    expect(gate.begin(f.sample(3)), isNull);
    expect(gate.inspect(f.sample(3)), denied);
  });
}
