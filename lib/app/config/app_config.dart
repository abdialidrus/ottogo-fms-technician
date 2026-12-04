import '../../core/network/api_config.dart';
import 'app_environment.dart';

/// Validated runtime configuration, not a credential or authorization grant.
/// The bootstrap owner must supply the actual native flavor (not an assumed
/// value derived from the selected Dart entry point).
final class AppConfig {
  factory AppConfig({
    required AppEnvironment environment,
    required String nativeFlavor,
    required String apiBaseUrl,
  }) {
    if (nativeFlavor != environment.name) {
      throw ArgumentError('Native flavor and application environment mismatch.');
    }
    return AppConfig._(
      environment: environment,
      api: ApiConfig(baseUrl: apiBaseUrl),
    );
  }

  const AppConfig._({required this.environment, required this.api});

  final AppEnvironment environment;
  final ApiConfig api;

  /// Deliberately omits host and other configuration details from diagnostics.
  @override
  String toString() => 'AppConfig(${environment.name})';
}
