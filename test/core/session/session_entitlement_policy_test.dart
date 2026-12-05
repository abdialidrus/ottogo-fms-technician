import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/session/data/profile_entitlement_decoder.dart';
import 'package:ottogo_fms_technician/core/session/domain/profile_entitlement_facts.dart';
import 'package:ottogo_fms_technician/core/session/domain/synthetic_entitlement_policy.dart';
import 'package:ottogo_fms_technician/core/storage/domain/storage_identity.dart';

AccountStoreIdentity owner({
  String account = 'synthetic-a',
  String base = 'https://session-fixture.example.invalid/api/',
  StorageEnvironment environment = StorageEnvironment.development,
}) => AccountStoreIdentity(
  environment: environment, apiBase: Uri.parse(base), accountId: account,
);

WorkspaceIdentity scope({
  AccountStoreIdentity? account,
  String org = 'org-a',
  String group = 'group-a',
  String epoch = 'epoch-a',
}) => WorkspaceIdentity(
  owner: account ?? owner(), organizationId: org, groupId: group, epoch: epoch,
);

Map<String, Object?> module({
  String key = 'fixture.vehicle.read',
  String? package = 'fixture.inventory',
  String? action = 'read',
  bool active = true,
  bool granted = true,
}) => {
  'key': key, 'packageKey': package, 'action': action,
  'active': active, 'granted': granted,
};

Map<String, Object?> group({
  String id = 'group-a', String org = 'org-a', bool active = true,
}) => {'id': id, 'organizationId': org, 'active': active};

Map<String, Object?> body({
  Map<String, Object?> overrides = const {},
  List<Map<String, Object?>>? modules,
  List<Map<String, Object?>>? groups,
}) => {
  'data': <String, Object?>{
    'id': 'synthetic-a', 'active': true, 'isFirstLogin': false,
    'userType': 'SYNTHETIC_TECHNICIAN', 'orgRole': 'synthetic-role',
    'organizationId': 'org-a',
    'organization': <String, Object?>{'id': 'org-a', 'active': true},
    'modules': modules ?? [module()],
    'groups': groups ?? [group()],
    ...overrides,
  },
};

const decoder = ProfileEntitlementDecoder();
ProfileEntitlementFacts decode(
  Object? input, {AccountStoreIdentity? account},
) => (decoder.decode(input, account ?? owner())
    as Ok<ProfileEntitlementFacts>).value;

EntitlementDecision assess(
  Object? input, {
  WorkspaceIdentity? requested,
  TechnicianOperation operation = TechnicianOperation.vehicleRead,
}) => SyntheticEntitlementPolicy.evaluate(
  decode(input), requested ?? scope(), operation,
);

void main() {
  const deny = EntitlementDecision.denied;
  const candidate = EntitlementDecision.syntheticCandidateOnly;

  test('projection retains distinct organization IDs without normalizing', () {
    final facts = decode(body(overrides: {
      'organization': {'id': 'org-b', 'active': true},
      'email': 'synthetic@example.invalid',
    }));
    expect(facts.organizationId, 'org-a');
    expect(facts.nestedOrganizationId, 'org-b');
    expect(facts.toString(), 'ProfileEntitlementFacts(redacted)');
    expect(SyntheticEntitlementPolicy.evaluate(
      facts, scope(), TechnicianOperation.vehicleRead), deny);
  });

  test('decoder rejects mismatched account and wrong envelope', () {
    for (final input in [
      body(overrides: {'id': 'synthetic-b'}),
      {'id': 'synthetic-a'},
      {'data': []},
    ]) {
      expect(decoder.decode(input, owner()), isA<Err<ProfileEntitlementFacts>>());
    }
  });

  test('decoder rejects missing or malformed required fields', () {
    for (final overrides in <Map<String, Object?>>[
      {'active': 'true'}, {'isFirstLogin': null}, {'modules': null},
      {'groups': {}}, {'userType': ' '},
      {'modules': [{'key': 'fixture.vehicle.read', 'active': true}]},
      {'groups': [{'id': 'group-a', 'active': true}]},
      {'organization': {'id': 'org-a', 'active': 1}},
    ]) {
      expect(decoder.decode(body(overrides: overrides), owner()),
          isA<Err<ProfileEntitlementFacts>>());
    }
  });

  test('facts defensively copy module and group collections', () {
    final modules = [module()];
    final groups = [group()];
    final facts = decode(body(modules: modules, groups: groups));
    modules.clear();
    groups.clear();
    expect(facts.modules, hasLength(1));
    expect(facts.groups, hasLength(1));
    expect(() => facts.modules.clear(), throwsUnsupportedError);
    expect(() => facts.groups.clear(), throwsUnsupportedError);
  });

  test('exact fixture read candidate does not grant other operations', () {
    expect(assess(body()), candidate);
    for (final op in TechnicianOperation.values) {
      if (op == TechnicianOperation.vehicleRead) continue;
      expect(assess(body(), operation: op), deny);
    }
    expect(assess(body(modules: [module(key: 'fixture.gps.read')]),
      operation: TechnicianOperation.gpsRead), candidate);
  });

  test('operational policy denies every operation even with matching facts', () {
    final facts = decode(body(modules: [
      module(), module(key: 'fixture.gps.read'),
    ]));
    for (final op in TechnicianOperation.values) {
      expect(OperationalEntitlementPolicy.evaluate(facts, scope(), op), deny);
    }
  });

  test('foreign owner, origin, environment and workspace never qualify', () {
    final facts = decode(body());
    for (final requested in [
      scope(account: owner(account: 'synthetic-b')),
      scope(account: owner(base: 'https://other.example.invalid/api/')),
      scope(account: owner(environment: StorageEnvironment.staging)),
      scope(org: 'org-b'), scope(group: 'group-b'), scope(epoch: 'epoch-b'),
    ]) {
      expect(SyntheticEntitlementPolicy.evaluate(
        facts, requested, TechnicianOperation.vehicleRead), deny);
    }
    final foreign = owner(base: 'https://other.example.invalid/api/');
    expect(SyntheticEntitlementPolicy.evaluate(
      decode(body(), account: foreign), scope(account: foreign),
      TechnicianOperation.vehicleRead), deny);
  });

  test('inactive, first login or unverified organization cannot qualify', () {
    for (final overrides in <Map<String, Object?>>[
      {'active': false}, {'isFirstLogin': true}, {'organization': null},
      {'organizationId': null}, {'organization': {'active': true}},
      {'organization': {'id': 'org-a', 'active': false}},
    ]) {
      expect(assess(body(overrides: overrides)), deny);
    }
  });

  test('role labels and feature labels cannot substitute for permission', () {
    expect(assess(body(overrides: {
      'userType': 'ORG_USER', 'orgRole': 'ADMIN',
    })), deny);
    expect(assess(body(overrides: {
      'orgRole': 'ADMIN', 'features': ['monitoring_fleet'],
    }, modules: [])), deny);
    expect(assess(body(modules: [module(key: 'vehicle.create')])), deny);
  });

  test('group evidence must be explicit, unique, active and same organization', () {
    for (final groups in <List<Map<String, Object?>>>[
      [], [group(active: false)], [group(id: 'group-b')],
      [group(), group(active: false)], [group(), group(org: 'org-b')],
      [group(), group(id: '*')], [group(), group(id: 'group-b', org: 'org-b')],
    ]) {
      expect(assess(body(groups: groups)), deny);
    }
  });

  test('module evidence must be exact, active, granted and unambiguous', () {
    for (final modules in <List<Map<String, Object?>>>[
      [], [module(active: false)], [module(granted: false)],
      [module(action: 'write')], [module(package: null)], [module(action: null)],
      [module(package: 'other')], [module(key: 'Fixture.vehicle.read')],
      [module(), module()], [module(), module(granted: false)],
      [module(), module(key: '*')],
    ]) {
      expect(assess(body(modules: modules)), deny);
    }
  });

  test('FAP, BAST, export and mutation remain denied independently', () {
    final facts = decode(body(modules: [
      module(), module(key: 'fixture.gps.read'),
      module(key: 'fixture.bast.finalize', action: 'write'),
      module(key: 'fixture.fap.read'),
    ]));
    for (final op in [
      TechnicianOperation.technicalFapRead, TechnicianOperation.bastRead,
      TechnicianOperation.documentPdfExport, TechnicianOperation.bastFinalize,
      TechnicianOperation.attachDevice, TechnicianOperation.detachDevice,
      TechnicianOperation.syncOdometer, TechnicianOperation.fuelPointAppend,
      TechnicianOperation.fuelPointUpdate,
    ]) {
      expect(SyntheticEntitlementPolicy.evaluate(facts, scope(), op), deny);
    }
  });
}
