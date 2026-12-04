import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/data/auth_contract.dart';
import 'package:ottogo_fms_technician/domain/auth.dart';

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
  test('missing authorization fields fail parsing', () {
    final body = profile();
    (body['data'] as Map).remove('modules');
    expect(() => parseProfile(body), throwsA(isA<AuthFailure>()));
  });
}
