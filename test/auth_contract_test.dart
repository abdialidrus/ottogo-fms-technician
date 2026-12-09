import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/data/auth_contract.dart';
import 'package:ottogo_fms_technician/domain/auth.dart';
import 'package:ottogo_fms_technician/features/authentication/domain/preview_workspace_context.dart';

Map<String, dynamic> identity() => {
  'id': 'synthetic-user', 'email': 'example@example.invalid', 'fullName': 'Example',
  'userType': 'ORG_USER', 'orgRole': 'ADMIN', 'active': true, 'isFirstLogin': false,
  'organizationId': 'synthetic-org',
  'organization': {'id': 'synthetic-org', 'name': 'Example', 'active': true},
};
Map<String, dynamic> module({bool active = true, bool granted = true}) =>
  {'key': 'vehicle.create', 'active': active, 'granted': granted};
Map<String, dynamic> profile({List<Map<String, dynamic>>? modules}) => {'data': {
  ...identity(), 'features': ['monitoring_fleet'], 'modules': modules ?? [module()],
  'groups': [{'id': 'group', 'organizationId': 'synthetic-org', 'name': 'Example',
    'code': 'EXAMPLE', 'active': true}],
}};

void main() {
  test('endpoint-specific envelopes', () {
    final login = parseLogin({'token': 'synthetic-token', 'user': identity()});
    expect(login.identity.id, 'synthetic-user');
    expect(parseProfile(profile()).allows('vehicle.create'), true);
    expect(parseProfile(profile()).allows('vehicle.update'), false);
    expect(() => parseProfile(identity()), throwsA(isA<AuthFailure>()));
    expect(() => parseLogin({'data': {'token': 'synthetic', 'user': identity()}}), throwsA(isA<AuthFailure>()));
    parseLogout({'message': 'Logout berhasil'});
  });
  test('inactive, denied and duplicate permissions fail closed', () {
    for (final modules in [[module(active: false)], [module(granted: false)], [module(), module()]]) {
      expect(parseProfile(profile(modules: modules)).allows('vehicle.create'), false);
    }
  });
  test('workspace review preserves conflicting organization IDs and denies selection', () {
    final body = profile();
    final data = body['data'] as Map<String, dynamic>;
    data['organization'] = {'id': 'other-org', 'name': 'Example', 'active': true};
    final parsed = parseProfile(body);
    expect(parsed.reportedOrganizationId, 'synthetic-org');
    expect(parsed.nestedOrganizationId, 'other-org');
    final options = PreviewWorkspaceOptions(parsed);
    expect(options.block, PreviewWorkspaceBlock.organizationMismatch);
    expect(options.groups, isEmpty);
    expect(options.select(parsed.groups.single), isNull);
  });
  test('workspace review excludes duplicate groups and rejects copied objects', () {
    final body = profile();
    final data = body['data'] as Map<String, dynamic>;
    final group = (data['groups'] as List).single as Map<String, dynamic>;
    data['groups'] = [group, {...group, 'organizationId': 'other-org'}];
    final duplicate = PreviewWorkspaceOptions(parseProfile(body));
    expect(duplicate.groups, isEmpty);
    final options = PreviewWorkspaceOptions(parseProfile(profile()));
    final exact = options.groups.single;
    expect(options.select(exact)?.groupId, exact.id);
    expect(options.select(AccountGroup(id: exact.id, organizationId: exact.organizationId,
      name: exact.name, code: exact.code, active: true)), isNull);
  });
  test('missing authorization fields fail parsing', () {
    final body = profile();
    (body['data'] as Map).remove('modules');
    expect(() => parseProfile(body), throwsA(isA<AuthFailure>()));
  });
}
