import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../presentation/app.dart';
import '../l10n/locked_reason.dart';
import 'app.dart';
import 'config/app_config.dart';
import 'config/app_environment.dart';
import 'config/bootstrap_policy.dart';
import 'di/app_dependencies.dart';
import 'di/injection.dart';
import 'portrait_preference.dart';

/// Shared entry point for the three configured environments. There is no
/// implicit environment, host, preview fallback or operational route.
Future<void> bootstrap(AppEnvironment environment) async {
  await initializeFlutter();
  final AppConfig config;
  try {
    config = validateConfiguredLaunch(
      environment: environment,
      nativeFlavor: appFlavor,
      apiBaseUrl: const String.fromEnvironment('FMS_API_BASE_URL'),
      demo: const bool.fromEnvironment('FMS_DEMO_MODE'),
      authPreview: const bool.fromEnvironment('FMS_AUTH_PREVIEW'),
    );
  } on ArgumentError {
    runApp(const LockedApp(reason: LockedReason.invalidConfig));
    return;
  }
  final AppDependencies dependencies;
  try {
    dependencies = await createAppDependencies(config);
  } on Object {
    // Safe startup gate; initialization cleanup is owned by AppDependencies.
    // Never display or log the raw exception here.
    runApp(const LockedApp(reason: LockedReason.startupFailed));
    return;
  }
  runApp(ConfiguredApp(dependencies: dependencies));
}
