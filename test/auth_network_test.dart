import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/data/dio_auth_gateway.dart';
import 'package:ottogo_fms_technician/domain/auth.dart';

void main() {
  test('reject insecure or non-origin configuration', () {
    for (final origin in ['http://example.invalid', 'https://example.invalid/api',
      'https://user:pass@example.invalid', 'https://example.invalid?token=synthetic']) {
      expect(() => createAuthClient(origin), throwsArgumentError);
    }
  });
  test('rate limit uses longest documented delay without exposing response', () {
    final request = RequestOptions(path: '/api/auth/login-mobile');
    final error = DioException(requestOptions: request,
      response: Response(requestOptions: request, statusCode: 429,
        headers: Headers.fromMap({'retry-after': ['30']}),
        data: {'retryAfterSeconds': 20, 'message': 'synthetic'}));
    final result = mapAuthFailure(error, login: true);
    expect(result.kind, AuthFailureKind.rateLimited);
    expect(result.retryAfterSeconds, 30);
  });
}
