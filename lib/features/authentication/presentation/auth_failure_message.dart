import '../../../l10n/generated/app_localizations.dart';
import '../../../l10n/generated/app_localizations_id.dart';
import '../../../core/domain/failure/failure.dart';
import 'bloc/auth_state.dart';

String authFailureMessage(Failure failure, AuthAction? action, {AppLocalizations? strings}) {
  final l10n = strings ?? AppLocalizationsId();
  if (action == AuthAction.logout) {
    return l10n.authFailureLogout;
  }
  return switch (failure) {
    AuthenticationFailure() => action == AuthAction.login
        ? l10n.authFailureLogin
        : l10n.authFailureSession,
    InactiveAccountFailure() => l10n.authFailureInactive,
    AuthorizationFailure() => l10n.authFailureForbidden,
    RateLimitFailure() => l10n.authFailureRate,
    NetworkFailure() || TimeoutFailure() => l10n.authFailureNetwork,
    AuthServiceFailure() || ServerFailure() => l10n.authFailureServer,
    SecurityFailure() => l10n.authFailureSecurity,
    InvalidResponseFailure() => l10n.authFailureResponse,
    StorageFailure() => l10n.authFailureStorage,
    ValidationFailure() => l10n.authFailureRequired,
    _ => l10n.authFailureGeneric,
  };
}
