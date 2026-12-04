import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../domain/auth.dart';
import '../../../domain/auth_session.dart';
import '../domain/auth_repository.dart';
import 'guarded_auth_gateway.dart';

/// Transitional adapter: retain the reviewed login/profile/vault ordering
/// and error semantics. Both guarded and historical gateways can be used in
/// synthetic regression fixtures; the preview composition uses guarded only.
final class LegacyAuthRepository implements AuthRepository {
  LegacyAuthRepository(this._session, {required void Function() closeTransport})
    : _closeTransport = closeTransport;

  final AuthSession _session;
  final void Function() _closeTransport;
  Future<void>? _closeFuture;

  @override
  AccountProfile? get profile => _session.profile;

  Future<Result<T>> _call<T>(Future<T> Function() action) async {
    if (_closeFuture != null) {
      return const Result.error(CancelledFailure());
    }
    try {
      return Result.ok(await action());
    } on AuthFailure catch (failure) {
      return Result.error(failure is GuardedAuthFailure
          ? failure.failure : mapLegacyAuthFailure(failure));
    }
  }

  @override
  Future<Result<void>> initialize() => _call(_session.initialize);

  @override
  Future<Result<AccountProfile>> login(LoginParams params) =>
      _call(() => _session.login(params.email, params.password));

  @override
  Future<Result<AccountProfile>> refresh() => _call(_session.refresh);

  @override
  Future<Result<void>> logout() => _call(_session.logout);

  /// Called only after the Bloc drains its admitted operation. Clear local
  /// state and vault without initiating a remote logout on widget teardown.
  @override
  Future<void> close() => _closeFuture ??= _dispose();

  Future<void> _dispose() async {
    try {
      await _session.initialize();
    } finally {
      _closeTransport();
    }
  }
}

Failure mapLegacyAuthFailure(AuthFailure failure) => switch (failure.kind) {
  AuthFailureKind.invalidCredentials ||
  AuthFailureKind.unauthorized => const AuthenticationFailure(),
  AuthFailureKind.inactive => const InactiveAccountFailure(),
  AuthFailureKind.forbidden => const AuthorizationFailure(),
  AuthFailureKind.rateLimited => _rateLimit(failure.retryAfterSeconds),
  AuthFailureKind.network => const NetworkFailure(),
  AuthFailureKind.server => const AuthServiceFailure(),
  AuthFailureKind.invalidResponse => const InvalidResponseFailure(),
  AuthFailureKind.storage => const StorageFailure(),
  AuthFailureKind.unexpected => const UnexpectedFailure(),
};

RateLimitFailure _rateLimit(int? seconds) {
  final delay = seconds ?? 10;
  // Legacy mapper already applies a 10-second floor. Preserve it here too.
  // An excessive delay cannot become a shorter retry window.
  if (delay > const Duration(days: 30).inSeconds) {
    return RateLimitFailure();
  }
  return RateLimitFailure(retryAfter: Duration(seconds: delay < 10 ? 10 : delay));
}
