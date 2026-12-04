import '../../../l10n/generated/app_localizations.dart';
import '../../../l10n/generated/app_localizations_id.dart';
import '../../../core/domain/failure/failure.dart';

String workFailureMessage(Failure failure, {bool afterCommit = false, AppLocalizations? strings}) {
  final l10n = strings ?? AppLocalizationsId();
  if (afterCommit) {
    return l10n.workFailureCommitted;
  }
  return switch (failure) {
    ConflictFailure() =>
      l10n.workFailureConflict,
    InvalidOperationFailure() =>
      l10n.workFailureInvalid,
    ValidationFailure() => l10n.workFailureValidation,
    CancelledFailure() => l10n.workFailureCancelled,
    _ => l10n.workFailureGeneric,
  };
}
