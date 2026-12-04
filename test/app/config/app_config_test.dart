import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/app/config/app_config.dart';
import 'package:ottogo_fms_technician/app/config/app_environment.dart';

void main() {
  test('all environments require exact explicit names', () {
    for (final environment in AppEnvironment.values) {
      expect(AppEnvironment.parse(environment.name), environment);
    }
    for (final input in ['', 'dev', 'Production', ' production', 'unknown']) {
      expect(() => AppEnvironment.parse(input), throwsArgumentError);
    }
  });

  test('native flavor and entry environment must match', () {
    for (final environment in AppEnvironment.values) {
      final config = AppConfig(
        environment: environment,
        nativeFlavor: environment.name,
        apiBaseUrl: 'https://${environment.name}.example.invalid/api/',
      );
      expect(config.environment, environment);
      expect(config.api.baseUri.path, '/api/');
      expect(config.toString(), 'AppConfig(${environment.name})');
      for (final wrong in ['', 'unknown', ...AppEnvironment.values
          .where((value) => value != environment).map((value) => value.name)]) {
        expect(
          () => AppConfig(
            environment: environment,
            nativeFlavor: wrong,
            apiBaseUrl: 'https://example.invalid/api/',
          ),
          throwsArgumentError,
        );
      }
    }
  });

  test('invalid or missing API base fails before DI is constructed', () {
    for (final url in ['', 'http://example.invalid/api/',
      'https://example.invalid/api/v1/', 'https://user:secret@example.invalid/api/']) {
      expect(
        () => AppConfig(
          environment: AppEnvironment.development,
          nativeFlavor: 'development',
          apiBaseUrl: url,
        ),
        throwsArgumentError,
      );
    }
  });
}
