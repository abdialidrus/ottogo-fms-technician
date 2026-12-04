import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';

void main() {
  test('explicit FMS prefix and custom port are preserved', () {
    final config = ApiConfig(baseUrl: 'https://example.invalid:8443/api/');
    expect(
      config.endpoint('vehicles/ABC_123/meter').toString(),
      'https://example.invalid:8443/api/vehicles/ABC_123/meter',
    );
    expect(config.connectTimeout, const Duration(seconds: 15));
  });

  test('reject invalid, ambiguous or non-FMS base configurations', () {
    for (final value in [
      'http://example.invalid/api/',
      'https://example.invalid/',
      'https://example.invalid/api/v1/',
      'https://example.invalid/api/../api/',
      'https://example.invalid/%61pi/',
      'https://user:secret@example.invalid/api/',
      'https://example.invalid/api/?x=1',
      'https://example.invalid/api/#x',
      'https://example.invalid:0/api/',
      ' https://example.invalid/api/',
      'https://example.invalid/api/\n',
      'https://example.invalid/api/\r',
      'https://example.invalid/api/\t',
    ]) {
      expect(() => ApiConfig(baseUrl: value), throwsArgumentError);
    }
    expect(
      () => ApiConfig(
        baseUrl: 'https://example.invalid/api/',
        connectTimeout: Duration.zero,
      ),
      throwsArgumentError,
    );
  });

  test('reject raw and encoded traversal and absolute endpoints', () {
    final config = ApiConfig(baseUrl: 'https://example.invalid/api/');
    for (final path in [
      '', '/', '/vehicles', '//evil.invalid/x', 'https://evil.invalid/x',
      '../vehicles', 'vehicles/./x', 'vehicles/../x', 'vehicles//x',
      'vehicles/%2e%2e', 'vehicles/%252e%252e', 'vehicles/a%2Fb',
      r'vehicles\x', 'vehicles?token=x', 'vehicles#x', ' vehicles', 'vehicles/',
      'vehicles\n',
    ]) {
      expect(() => config.endpoint(path), throwsArgumentError);
    }
  });
}
