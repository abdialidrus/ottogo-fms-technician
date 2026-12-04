import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/domain/auth.dart';
import 'package:ottogo_fms_technician/domain/auth_session.dart';

const identity = AccountIdentity(id: 'user', email: 'example@example.invalid', fullName: 'Example',
  userType: 'ORG_USER', active: true, isFirstLogin: false);
class FakeGateway implements AuthGateway {
  AccountIdentity current = identity;
  AuthFailure? profileFailure;
  bool logoutFails = false;
  int logoutCalls = 0;
  @override
  Future<LoginGrant> login(String email, String password) async => const LoginGrant(token: 'synthetic', identity: identity);
  @override
  Future<AccountProfile> profile(String token) async {
    if (profileFailure != null) throw profileFailure!;
    return AccountProfile(identity: current, features: [], modules: [], groups: []);
  }
  @override
  Future<void> logout(String token) async {
    logoutCalls++;
    if (logoutFails) throw const AuthFailure(AuthFailureKind.network);
  }
}
class FakeVault implements CredentialVault {
  String? saved;
  bool saveFails = false;
  @override
  Future<void> save(String token) async {
    if (saveFails) throw StateError('Synthetic failure');
    saved = token;
  }
  @override
  Future<void> clear() async { saved = null; }
}

void main() {
  test('online login validates profile before saving token', () async {
    final api = FakeGateway(), vault = FakeVault();
    final session = AuthSession(api, vault);
    await session.initialize();
    await session.login('example@example.invalid', 'synthetic');
    expect(session.profile?.identity.id, 'user');
    expect(vault.saved, 'synthetic');
  });
  test('profile mismatch or storage failure cannot authorize session', () async {
    final api = FakeGateway()..current = const AccountIdentity(id: 'other', email: 'other@example.invalid',
      fullName: 'Other', userType: 'ORG_USER', active: true, isFirstLogin: false);
    final vault = FakeVault();
    final session = AuthSession(api, vault);
    await expectLater(session.login('example@example.invalid', 'synthetic'), throwsA(isA<AuthFailure>()));
    expect(session.profile, isNull);
    expect(vault.saved, isNull);
    api.current = identity;
    vault.saveFails = true;
    await expectLater(session.login('example@example.invalid', 'synthetic'), throwsA(isA<AuthFailure>()));
    expect(session.profile, isNull);
    expect(api.logoutCalls, 2);
  });
  test('unauthorized refresh locks session and clears token', () async {
    final api = FakeGateway(), vault = FakeVault();
    final session = AuthSession(api, vault);
    await session.login('example@example.invalid', 'synthetic');
    api.profileFailure = const AuthFailure(AuthFailureKind.unauthorized);
    await expectLater(session.refresh(), throwsA(isA<AuthFailure>()));
    expect(session.profile, isNull);
    expect(vault.saved, isNull);
  });
  test('logout failure still clears local session', () async {
    final api = FakeGateway(), vault = FakeVault();
    final session = AuthSession(api, vault);
    await session.login('example@example.invalid', 'synthetic');
    api.logoutFails = true;
    await expectLater(session.logout(), throwsA(isA<AuthFailure>()));
    expect(session.profile, isNull);
    expect(vault.saved, isNull);
  });
}
