import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/network/api_client.dart';
import 'package:ottogo_fms_technician/domain/auth.dart';
import 'package:ottogo_fms_technician/domain/auth_session.dart';
import 'package:ottogo_fms_technician/features/authentication/data/guarded_auth_gateway.dart';
import 'package:ottogo_fms_technician/features/authentication/data/legacy_auth_repository.dart';
import 'package:ottogo_fms_technician/features/authentication/domain/auth_repository.dart';

const _identity = <String, Object>{
  'id': 'synthetic-user', 'email': 'user@example.invalid',
  'fullName': 'Synthetic', 'userType': 'ORG_USER',
  'active': true, 'isFirstLogin': true,
};
const _params = LoginParams(email: 'user@example.invalid', password: 'synthetic-password');

final class _Reply {
  const _Reply(this.status, this.body, {this.headers = const {}});
  final int status;
  final String body;
  final Map<String, List<String>> headers;
}

final class _Adapter implements HttpClientAdapter {
  final replies = <_Reply>[];
  final paths = <String>[];
  final methods = <String>[];
  final bodies = <String>[];
  final authorizations = <Object?>[];
  Object? error;
  int closes = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? stream, Future<void>? cancelFuture) async {
    paths.add(options.uri.path);
    methods.add(options.method);
    authorizations.add(options.headers['Authorization']);
    expect(options.uri.host, 'example.invalid');
    expect(options.uri.hasQuery, isFalse);
    expect(options.followRedirects, isFalse);
    bodies.add(stream == null ? '' : utf8.decode(
      await stream.expand((bytes) => bytes).toList(),
    ));
    final failure = error;
    if (failure != null) {
      throw DioException(requestOptions: options,
        type: DioExceptionType.connectionError, error: failure);
    }
    final reply = replies.removeAt(0);
    return ResponseBody.fromString(reply.body, reply.status,
      headers: {Headers.contentTypeHeader: ['application/json'], ...reply.headers});
  }

  @override
  void close({bool force = false}) { closes++; }
}

final class _Vault implements CredentialVault {
  String? token;
  @override
  Future<void> save(String value) async { token = value; }
  @override
  Future<void> clear() async { token = null; }
}

_Reply loginReply({String token = 'synthetic-token'}) =>
    _Reply(200, jsonEncode({'token': token, 'user': _identity}));
_Reply profileReply({String id = 'synthetic-user'}) => _Reply(200, jsonEncode({
  'data': {..._identity, 'id': id, 'features': [], 'modules': [], 'groups': []},
}));
const _logoutReply = _Reply(200, '{"message":"synthetic"}');

void main() {
  late _Adapter adapter;
  late _Vault vault;
  late ApiClient client;
  late LegacyAuthRepository repository;
  setUp(() async {
    adapter = _Adapter();
    vault = _Vault();
    client = ApiClient(config: authPreviewApiConfig('https://example.invalid'),
      adapter: adapter, clock: () => DateTime.utc(2026, 12, 4));
    repository = LegacyAuthRepository(AuthSession(GuardedAuthGateway(client), vault),
      closeTransport: client.close);
    addTearDown(repository.close);
    await repository.initialize();
  });

  test('auth preview origin is explicit and canonical', () {
    expect(authPreviewApiConfig('https://example.invalid:8443/').baseUri.toString(),
      'https://example.invalid:8443/api/');
    for (final value in ['', 'http://example.invalid', 'https://user:secret@example.invalid',
      'https://example.invalid/api/', 'https://example.invalid/?q=1',
      'https://example.invalid/#x', 'https://example.invalid\n']) {
      expect(() => authPreviewApiConfig(value), throwsArgumentError);
    }
  });

  test('login/profile/logout use exact paths, bodies and per-request bearer', () async {
    adapter.replies.addAll([loginReply(), profileReply(), _logoutReply]);
    final result = await repository.login(_params);
    expect((result as Ok<AccountProfile>).value.identity.isFirstLogin, isTrue);
    expect(vault.token, 'synthetic-token');
    expect(await repository.logout(), isA<Ok<void>>());
    expect(vault.token, isNull);
    expect(repository.profile, isNull);
    expect(adapter.paths, ['/api/auth/login-mobile', '/api/auth/me', '/api/auth/logout']);
    expect(adapter.methods, ['POST', 'GET', 'POST']);
    expect(jsonDecode(adapter.bodies.first), {'email': _params.email, 'password': _params.password});
    expect(adapter.bodies.skip(1), ['', '']);
    expect(adapter.authorizations, [null, 'Bearer synthetic-token', 'Bearer synthetic-token']);
  });

  test('inactive 403 is auth-specific; ordinary forbidden stays distinct', () async {
    adapter.replies.addAll([
      const _Reply(403, '{"error":"account_inactive","message":"synthetic-private"}'),
      const _Reply(403, '{"error":"other"}'),
      const _Reply(403, '{"error":"account_inactive"}'),
    ]);
    final inactive = await repository.login(_params);
    expect((inactive as Err<AccountProfile>).failure, const InactiveAccountFailure());
    final forbidden = await repository.login(_params);
    expect((forbidden as Err<AccountProfile>).failure, const AuthorizationFailure());
    final generic = await client.request(method: ApiMethod.get, path: 'vehicles', decode: (_) => 1);
    expect((generic as Err<int>).failure, const AuthorizationFailure());
    expect(vault.token, isNull);
  });

  test('auth 429 selects max valid delay, with ten-second fallback', () async {
    adapter.replies.addAll([
      const _Reply(429, '{"retryAfterSeconds":45}', headers: {'retry-after': ['30']}),
      const _Reply(429, '{"retryAfterSeconds":15}', headers: {'retry-after': ['60']}),
      const _Reply(429, '{}'),
      const _Reply(429, '{broken', headers: {'retry-after': ['22']}),
    ]);
    for (final seconds in [45, 60, 10, 22]) {
      final result = await repository.login(_params);
      expect((result as Err<AccountProfile>).failure,
        RateLimitFailure(retryAfter: Duration(seconds: seconds)));
    }
    expect(adapter.paths, List<String>.filled(4, '/api/auth/login-mobile'));
  });

  test('ambiguous or excessive auth retry metadata is fail-closed', () async {
    adapter.replies.addAll([
      const _Reply(429, '{"retryAfterSeconds":3000000}'),
      const _Reply(429, '{"retryAfterSeconds":15}', headers: {'retry-after': ['2592001']}),
      const _Reply(429, '{}', headers: {'retry-after': ['20', '40']}),
      const _Reply(429, '{"retryAfterSeconds":"600"}'),
      const _Reply(429, '{"retryAfterSeconds":-1}'),
    ]);
    for (var i = 0; i < 5; i++) {
      final result = await repository.login(_params);
      expect((result as Err<AccountProfile>).failure, RateLimitFailure());
    }
  });

  test('exact server status survives typed bridge without raw payload', () async {
    adapter.replies.add(const _Reply(503, '{"secret":"synthetic-private"}'));
    final result = await repository.login(_params);
    expect((result as Err<AccountProfile>).failure, ServerFailure(503));
    expect(repository.profile, isNull);
  });

  test('invalid issued bearer never dispatches profile or saves credential', () async {
    adapter.replies.add(loginReply(token: 'bad\r\nheader'));
    final result = await repository.login(_params);
    expect((result as Err<AccountProfile>).failure, const SecurityFailure());
    expect(adapter.paths, ['/api/auth/login-mobile']);
    expect(vault.token, isNull);
  });

  test('malformed successful login envelope is typed invalid response', () async {
    adapter.replies.add(const _Reply(200, '{"data":{}}'));
    final result = await repository.login(_params);
    expect((result as Err<AccountProfile>).failure, const InvalidResponseFailure());
    expect(vault.token, isNull);
  });

  test('profile mismatch revokes issued token best-effort and never publishes', () async {
    adapter.replies.addAll([loginReply(), profileReply(id: 'other'), _logoutReply]);
    final result = await repository.login(_params);
    expect((result as Err<AccountProfile>).failure, const InvalidResponseFailure());
    expect(adapter.paths.last, '/api/auth/logout');
    expect(vault.token, isNull);
    expect(repository.profile, isNull);
  });

  test('401 and malformed profile invalidate previously verified preview', () async {
    for (final reply in [const _Reply(401, '{broken'), const _Reply(200, '{"data":{}}')]) {
      adapter.replies.addAll([loginReply(), profileReply(), reply]);
      expect(await repository.login(_params), isA<Ok<AccountProfile>>());
      expect(await repository.refresh(), isA<Err<AccountProfile>>());
      expect(vault.token, isNull);
      expect(repository.profile, isNull);
    }
  });

  test('TLS failure is distinct and invalidates previous preview', () async {
    adapter.replies.addAll([loginReply(), profileReply()]);
    await repository.login(_params);
    adapter.error = const HandshakeException();
    final result = await repository.refresh();
    expect((result as Err<AccountProfile>).failure, const SecurityFailure());
    expect(repository.profile, isNull);
    expect(vault.token, isNull);
  });

  test('logout error closes local session; close is idempotent without HTTP', () async {
    adapter.replies.addAll([loginReply(), profileReply(), const _Reply(500, '{}')]);
    await repository.login(_params);
    final result = await repository.logout();
    expect((result as Err<void>).failure, ServerFailure(500));
    expect(repository.profile, isNull);
    expect(vault.token, isNull);
    await repository.close();
    await repository.close();
    expect(adapter.closes, 1);
    expect(adapter.paths, hasLength(3));
  });
}
