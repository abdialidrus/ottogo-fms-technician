/// Explicit environments. No fallback to production on invalid input.
enum AppEnvironment {
  development,
  staging,
  production;

  /// Exact names must match the native flavor/scheme and Dart entry point.
  static AppEnvironment parse(String raw) => switch (raw) {
    'development' => AppEnvironment.development,
    'staging' => AppEnvironment.staging,
    'production' => AppEnvironment.production,
    _ => throw ArgumentError('Unknown application environment.'),
  };
}
