import '../../../../core/domain/failure/failure.dart';
import '../../../../domain/auth.dart';

enum AuthAction { initialize, login, refresh, logout }

/// Display state only. Never contains credentials, raw errors or response
/// bodies. A profile is only a preview snapshot, not operational permission.
final class AuthState {
  const AuthState({
    this.ready = false,
    this.busy = false,
    this.profile,
    this.failure,
    this.action,
    this.stale = false,
    this.retryDeadline,
    this.retryBlocked = false,
    this.loggedOut = false,
  });

  final bool ready;
  final bool busy;
  final AccountProfile? profile;
  final Failure? failure;
  final AuthAction? action;
  final bool stale;
  final Duration? retryDeadline;
  final bool retryBlocked;
  final bool loggedOut;
}
