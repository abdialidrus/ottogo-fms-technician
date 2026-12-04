import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app/config/bootstrap_policy.dart';
import 'app/legacy_preview.dart';
import 'app/portrait_preference.dart';

/// Default is locked. Only an explicit unflavored debug preview may launch
/// legacy features. Configured builds must select the matching entry point.
Future<void> main() async {
  await initializeFlutter();
  await launchLegacyPreview(
    selectLegacyLaunchMode(
      debug: kDebugMode,
      nativeFlavor: appFlavor,
      demo: const bool.fromEnvironment('FMS_DEMO_MODE'),
      authPreview: const bool.fromEnvironment('FMS_AUTH_PREVIEW'),
    ),
  );
}
