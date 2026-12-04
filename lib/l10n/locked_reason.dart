import 'generated/app_localizations.dart';

/// Safe presentation reasons for the locked shell. Not an access decision.
enum LockedReason {
  defaultLock,
  invalidConfig,
  startupFailed,
  operational,
  invalidOrigin,
  explicitDevelopment,
  storageFailed,
}

String lockedReasonMessage(AppLocalizations strings, LockedReason reason) =>
    switch (reason) {
      LockedReason.defaultLock => strings.lockedDefault,
      LockedReason.invalidConfig => strings.lockedInvalidConfig,
      LockedReason.startupFailed => strings.lockedStartupFailed,
      LockedReason.operational => strings.lockedOperational,
      LockedReason.invalidOrigin => strings.lockedInvalidOrigin,
      LockedReason.explicitDevelopment => strings.lockedExplicitDevelopment,
      LockedReason.storageFailed => strings.lockedStorageFailed,
    };
