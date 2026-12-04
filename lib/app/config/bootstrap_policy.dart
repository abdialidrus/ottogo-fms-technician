import 'app_config.dart';
import 'app_environment.dart';

/// The legacy previews are intentionally limited to unflavored debug builds.
/// A configured environment never falls back to either preview.
enum LegacyLaunchMode { locked, demo, authPreview }

LegacyLaunchMode selectLegacyLaunchMode({
  required bool debug,
  required String? nativeFlavor,
  required bool demo,
  required bool authPreview,
}) {
  if (!debug || nativeFlavor != null || demo == authPreview) {
    return LegacyLaunchMode.locked;
  }
  return demo ? LegacyLaunchMode.demo : LegacyLaunchMode.authPreview;
}

/// Validate before creating a dependency container. Flavor is supplied by
/// Flutter tooling; it is not a runtime attestation of native app identity.
AppConfig validateConfiguredLaunch({
  required AppEnvironment environment,
  required String? nativeFlavor,
  required String apiBaseUrl,
  required bool demo,
  required bool authPreview,
}) {
  if (demo || authPreview) {
    throw ArgumentError('Legacy preview flags are not supported in flavors.');
  }
  return AppConfig(
    environment: environment,
    nativeFlavor: nativeFlavor ?? '',
    apiBaseUrl: apiBaseUrl,
  );
}
