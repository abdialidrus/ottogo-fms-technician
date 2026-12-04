import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_config.dart';
import '../../../data/auth_contract.dart';
import '../../../domain/auth.dart';

/// Compatibility bridge: retain the exact typed Failure while presenting
/// the legacy session with the classification it needs for invalidation.
final class GuardedAuthFailure extends AuthFailure {
  GuardedAuthFailure(this.failure, {required bool login})
    : super(_kind(failure, login: login));

  final Failure failure;

  static AuthFailureKind _kind(Failure failure, {required bool login}) =>
      switch (failure) {
        AuthenticationFailure() => login
            ? AuthFailureKind.invalidCredentials
            : AuthFailureKind.unauthorized,
        InactiveAccountFailure() => AuthFailureKind.inactive,
        AuthorizationFailure() => AuthFailureKind.forbidden,
        RateLimitFailure() => AuthFailureKind.rateLimited,
        NetworkFailure() || TimeoutFailure() => AuthFailureKind.network,
        ServerFailure() || AuthServiceFailure() => AuthFailureKind.server,
        // A transport-security or schema failure must invalidate an existing
        // preview session, not be treated as an ordinary offline failure.
        SecurityFailure() || InvalidResponseFailure() =>
          AuthFailureKind.invalidResponse,
        StorageFailure() => AuthFailureKind.storage,
        _ => AuthFailureKind.unexpected,
      };

  @override
  String toString() => 'GuardedAuthFailure(${failure.code.value})';
}

/// Exact FMS paths and envelopes. ApiClient owns the HTTP configuration;
/// no raw Dio, header overrides, automatic retries or token restoration.
final class GuardedAuthGateway implements AuthGateway {
  const GuardedAuthGateway(this._client);
  final ApiClient _client;

  T _decode<T>(Object? body, T Function(Object?) parse) {
    try {
      return parse(body);
    } on AuthFailure catch (failure) {
      if (failure.kind == AuthFailureKind.invalidResponse) {
        throw const FormatException('Invalid authentication response.');
      }
      rethrow;
    }
  }

  Future<T> _unwrap<T>(Future<Result<T>> pending, {bool login = false}) async {
    final result = await pending;
    switch (result) {
      case Ok<T>(:final value):
        return value;
      case Err<T>(:final failure):
        throw GuardedAuthFailure(failure, login: login);
    }
  }

  @override
  Future<LoginGrant> login(String email, String password) async {
    final grant = await _unwrap(
      _client.request<LoginGrant>(
        method: ApiMethod.post,
        path: 'auth/login-mobile',
        data: <String, String>{'email': email, 'password': password},
        decode: (body) => _decode(body, parseLogin),
      ),
      login: true,
    );
    if (!isValidBearerToken(grant.token)) {
      throw GuardedAuthFailure(const SecurityFailure(), login: true);
    }
    return grant;
  }

  @override
  Future<AccountProfile> profile(String token) => _unwrap(
    _client.request<AccountProfile>(
      method: ApiMethod.get,
      path: 'auth/me',
      bearerToken: token,
      decode: (body) => _decode(body, parseProfile),
    ),
  );

  @override
  Future<void> logout(String token) => _unwrap(
    _client.request<void>(
      method: ApiMethod.post,
      path: 'auth/logout',
      bearerToken: token,
      decode: (body) => _decode<void>(body, parseLogout),
    ),
  );
}

/// The legacy debug flag supplies an origin, not a URL with a path. Validate
/// raw syntax before converting to the canonical /api/ base. This is not an
/// approved-environment host allowlist.
ApiConfig authPreviewApiConfig(String origin) {
  final match = RegExp(r'^https://[A-Za-z0-9.\-\[\]:]+/?$').firstMatch(origin);
  if (match == null || match.end != origin.length) {
    throw ArgumentError('Expected an explicit HTTPS origin.');
  }
  final base = origin.endsWith('/') ? '${origin}api/' : '$origin/api/';
  return ApiConfig(baseUrl: base, sendTimeout: const Duration(seconds: 20));
}
