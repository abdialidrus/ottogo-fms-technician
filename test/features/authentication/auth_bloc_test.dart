import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/domain/auth.dart';
import 'package:ottogo_fms_technician/domain/auth_session.dart';
import 'package:ottogo_fms_technician/features/authentication/data/legacy_auth_repository.dart';
import 'package:ottogo_fms_technician/features/authentication/domain/auth_repository.dart';
import 'package:ottogo_fms_technician/features/authentication/presentation/bloc/auth_bloc.dart';

const _identity = AccountIdentity(id: 'synthetic', email: 'test@example.invalid',
  fullName: 'Synthetic', userType: 'ORG_USER', active: true, isFirstLogin: true);
const _params = LoginParams(email: 'test@example.invalid', password: 'synthetic');
final class _Gateway implements AuthGateway {
  int loginCalls = 0;
  int logoutCalls = 0;
  AuthFailure? failure;
  AuthFailure? profileFailure;
  AuthFailure? logoutFailure;
  Completer<LoginGrant>? gate;
  @override
  Future<LoginGrant> login(String email, String password) async {
    loginCalls++;
    final error = failure;
    if (error != null) throw error;
    final pending = gate;
    if (pending != null) return pending.future;
    return const LoginGrant(token: 'synthetic-token', identity: _identity);
  }
  @override
  Future<AccountProfile> profile(String token) async {
    final error = profileFailure;
    if (error != null) throw error;
    return AccountProfile(identity: _identity, features: [], modules: [], groups: []);
  }
  @override
  Future<void> logout(String token) async {
    logoutCalls++;
    final error = logoutFailure;
    if (error != null) throw error;
  }
}
final class _Vault implements CredentialVault {
  String? token;
  bool failClear = false;
  @override
  Future<void> clear() async {
    if (failClear) throw StateError('synthetic');
    token = null;
  }
  @override
  Future<void> save(String value) async { token = value; }
}

void main() {
  late _Gateway gateway;
  late _Vault vault;
  late AuthBloc bloc;
  late Duration elapsed;
  late int closed;
  setUp(() {
    gateway = _Gateway();
    vault = _Vault();
    elapsed = Duration.zero;
    closed = 0;
    bloc = AuthBloc(
      repository: LegacyAuthRepository(AuthSession(gateway, vault),
        closeTransport: () { closed++; }),
      elapsed: () => elapsed,
    );
    addTearDown(bloc.close);
  });

  test('fresh initialization clears old token and never restores profile', () async {
    vault.token = 'synthetic-old';
    expect(await bloc.login(_params), isA<Err<void>>());
    await bloc.initialize();
    expect(bloc.state.ready, isTrue);
    expect(bloc.state.profile, isNull);
    expect(vault.token, isNull);
    expect(gateway.loginCalls, 0);
    await bloc.login(_params);
    expect(bloc.state.profile?.identity.isFirstLogin, isTrue);
    expect(vault.token, 'synthetic-token');
  });

  test('duplicate login and conflicting intents are rejected at admission', () async {
    await bloc.initialize();
    final gate = Completer<LoginGrant>();
    gateway.gate = gate;
    addTearDown(() {
      if (!gate.isCompleted) {
        gate.complete(const LoginGrant(token: 'synthetic-token', identity: _identity));
      }
    });
    final first = bloc.login(_params);
    expect(await bloc.login(_params), isA<Err<void>>());
    expect(await bloc.logout(), isA<Err<void>>());
    gate.complete(const LoginGrant(token: 'synthetic-token', identity: _identity));
    expect(await first, isA<Ok<void>>());
    expect(gateway.loginCalls, 1);
  });

  test('inactive failure remains distinct from generic forbidden', () async {
    await bloc.initialize();
    gateway.failure = const AuthFailure(AuthFailureKind.inactive);
    final result = await bloc.login(_params);
    expect((result as Err<void>).failure, const InactiveAccountFailure());
    expect(bloc.state.profile, isNull);
    gateway.failure = const AuthFailure(AuthFailureKind.forbidden);
    await bloc.login(_params);
    expect(bloc.state.failure, const AuthorizationFailure());
  });

  test('429 countdown gates requests using monotonic elapsed time', () async {
    await bloc.initialize();
    gateway.failure = const AuthFailure(AuthFailureKind.rateLimited, retryAfterSeconds: 45);
    await bloc.login(_params);
    expect(bloc.remainingSeconds, 45);
    elapsed = const Duration(seconds: 44, milliseconds: 900);
    expect(bloc.remainingSeconds, 1);
    expect(await bloc.login(_params), isA<Err<void>>());
    expect(gateway.loginCalls, 1);
    elapsed = const Duration(seconds: 45);
    gateway.failure = null;
    expect(await bloc.login(_params), isA<Ok<void>>());
  });

  test('excessive cooldown cannot be converted into short retry', () async {
    await bloc.initialize();
    gateway.failure = const AuthFailure(AuthFailureKind.rateLimited, retryAfterSeconds: 3000000);
    await bloc.login(_params);
    elapsed = const Duration(days: 60);
    expect(bloc.coolingDown, isTrue);
    expect(bloc.state.retryBlocked, isTrue);
    expect(await bloc.login(_params), isA<Err<void>>());
    expect(gateway.loginCalls, 1);
  });

  test('refresh transient failure keeps stale preview; unauthorized clears it', () async {
    await bloc.initialize();
    await bloc.login(_params);
    gateway.profileFailure = const AuthFailure(AuthFailureKind.network);
    await bloc.refresh();
    expect(bloc.state.profile, isNotNull);
    expect(bloc.state.stale, isTrue);
    gateway.profileFailure = const AuthFailure(AuthFailureKind.unauthorized);
    await bloc.refresh();
    expect(bloc.state.profile, isNull);
    expect(vault.token, isNull);
    expect(bloc.state.failure, const AuthenticationFailure());
  });

  test('logout allowed in cooldown and failure closes local preview', () async {
    await bloc.initialize();
    await bloc.login(_params);
    gateway.profileFailure = const AuthFailure(AuthFailureKind.rateLimited, retryAfterSeconds: 45);
    await bloc.refresh();
    gateway.logoutFailure = const AuthFailure(AuthFailureKind.network);
    expect(await bloc.logout(), isA<Err<void>>());
    expect(gateway.logoutCalls, 1);
    expect(bloc.state.profile, isNull);
    expect(vault.token, isNull);
    expect(bloc.state.ready, isFalse);
    expect(bloc.coolingDown, isTrue);
  });

  test('storage failure during initialization fails closed', () async {
    vault.failClear = true;
    await bloc.initialize();
    expect(bloc.state.ready, isFalse);
    expect(bloc.state.failure, const StorageFailure());
    expect(await bloc.login(_params), isA<Err<void>>());
    vault.failClear = false;
    await bloc.initialize();
    expect(bloc.state.ready, isTrue);
  });

  test('close drains admitted login, suppresses publication and clears vault', () async {
    await bloc.initialize();
    final gate = Completer<LoginGrant>();
    gateway.gate = gate;
    addTearDown(() {
      if (!gate.isCompleted) {
        gate.complete(const LoginGrant(token: 'synthetic-token', identity: _identity));
      }
    });
    final pending = bloc.login(_params);
    final close = bloc.close();
    expect(bloc.close(), same(close));
    expect(await bloc.login(_params), isA<Err<void>>());
    gate.complete(const LoginGrant(token: 'synthetic-token', identity: _identity));
    await pending;
    await close;
    expect(bloc.state.profile, isNull);
    expect(vault.token, isNull);
    expect(closed, 1);
  });
}
