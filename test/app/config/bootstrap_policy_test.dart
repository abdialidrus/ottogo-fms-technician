import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/app/config/app_environment.dart';
import 'package:ottogo_fms_technician/app/config/bootstrap_policy.dart';

void main() {
  test('default and conflicting legacy flags are locked', () {
    for (final selected in [false, true]) {
      expect(
        selectLegacyLaunchMode(
          debug: true, nativeFlavor: null,
          demo: selected, authPreview: selected,
        ),
        LegacyLaunchMode.locked,
      );
    }
  });

  test('legacy previews are restricted to explicit unflavored debug builds', () {
    for (final debug in [false, true]) {
      for (final flavor in <String?>[null, '', 'development', 'staging', 'production', 'unknown']) {
        for (final demo in [false, true]) {
          final mode = selectLegacyLaunchMode(
            debug: debug, nativeFlavor: flavor,
            demo: demo, authPreview: !demo,
          );
          expect(mode, debug && flavor == null
              ? (demo ? LegacyLaunchMode.demo : LegacyLaunchMode.authPreview)
              : LegacyLaunchMode.locked);
        }
      }
    }
  });

  test('configured environments accept only matching flavor and explicit base', () {
    for (final environment in AppEnvironment.values) {
      final config = validateConfiguredLaunch(
        environment: environment, nativeFlavor: environment.name,
        apiBaseUrl: 'https://${environment.name}.example.invalid/api/',
        demo: false, authPreview: false,
      );
      expect(config.environment, environment);
      expect(config.api.baseUri.path, '/api/');
    }
  });

  test('missing, mismatched or unknown flavor fails closed', () {
    for (final flavor in <String?>[null, '', 'production', 'unknown']) {
      expect(() => validateConfiguredLaunch(
        environment: AppEnvironment.development, nativeFlavor: flavor,
        apiBaseUrl: 'https://dev.example.invalid/api/',
        demo: false, authPreview: false,
      ), throwsArgumentError);
    }
  });

  test('configured builds reject any legacy preview flags', () {
    for (final environment in AppEnvironment.values) {
      for (final flags in [(true, false), (false, true), (true, true)]) {
        expect(() => validateConfiguredLaunch(
          environment: environment, nativeFlavor: environment.name,
          apiBaseUrl: 'https://example.invalid/api/',
          demo: flags.$1, authPreview: flags.$2,
        ), throwsArgumentError);
      }
    }
  });

  test('invalid configured URL never falls back to a preview or production', () {
    for (final base in ['', 'http://example.invalid/api/', 'https://example.invalid/api/v1/']) {
      expect(() => validateConfiguredLaunch(
        environment: AppEnvironment.staging, nativeFlavor: 'staging',
        apiBaseUrl: base, demo: false, authPreview: false,
      ), throwsArgumentError);
    }
  });
}
