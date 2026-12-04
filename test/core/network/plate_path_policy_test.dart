import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';

void main() {
  test('only plate route allows encoded ASCII space', () {
    final config = ApiConfig(baseUrl: 'https://example.invalid/api/');
    expect(config.endpoint('vehicles/by-plate/B%201234%20XYZ').toString(),
      'https://example.invalid/api/vehicles/by-plate/B%201234%20XYZ');
    for (final path in ['vehicles/a%20b', 'vehicles/by-plate/a%2Fb',
      'vehicles/by-plate/%2e%2e', 'vehicles/by-plate/a%2520b',
      'vehicles/by-plate/a%20', 'vehicles/by-plate/a%20b/meter',
      'vehicles/by-plate/a%20b?x=y', 'vehicles/a\n']) {
      expect(() => config.endpoint(path), throwsArgumentError);
    }
  });
}
