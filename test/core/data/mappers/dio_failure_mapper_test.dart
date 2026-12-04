import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/data/mappers/dio_failure_mapper.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';

void main() {
  final now = DateTime.utc(2026, 12, 4, 12);
  final mapper = DioFailureMapper(clock: () => now);

  DioException status(int code, {Object? body, List<String>? retry}) {
    final request = RequestOptions(path: 'synthetic');
    return DioException(
      requestOptions: request,
      type: DioExceptionType.badResponse,
      response: Response<Object?>(
        requestOptions: request,
        statusCode: code,
        data: body,
        headers: Headers.fromMap({
          if (retry != null) 'retry-after': retry,
        }),
      ),
    );
  }

  test('HTTP mapping is independent of error body validity', () {
    for (final entry in <int, Failure>{
      401: const AuthenticationFailure(),
      403: const AuthorizationFailure(),
      404: const NotFoundFailure(),
      409: const ConflictFailure(),
      422: ValidationFailure({}),
      429: RateLimitFailure(),
      400: ClientFailure(400),
      503: ServerFailure(503),
      302: const InvalidResponseFailure(),
      201: const InvalidResponseFailure(),
    }.entries) {
      expect(mapper.map(status(entry.key, body: 'not json')), entry.value);
    }
  });

  test('validation allowlist and local codes do not leak server values', () {
    final result = mapper.map(
      status(422, body: {
        'errors': {
          'mv': ['synthetic-private-value'],
          'private-key': ['secret'],
          'liters': 7,
        },
      }),
      allowedValidationFields: {'mv', 'liters'},
    );
    expect(result, ValidationFailure({'mv': ['invalid']}));
  });

  test('retry-after supports seconds and canonical HTTP date', () {
    expect(mapper.map(status(429, retry: ['45'])),
        RateLimitFailure(retryAfter: const Duration(seconds: 45)));
    expect(parseRetryAfter([HttpDate.format(now.add(const Duration(seconds: 10)))], now: now),
        const Duration(seconds: 10));
    expect(parseRetryAfter([HttpDate.format(now.subtract(const Duration(days: 1)))], now: now),
        Duration.zero);
    expect(parseRetryAfter(['2592000'], now: now), const Duration(days: 30));
  });

  test('retry-after invalid or ambiguous metadata is ignored', () {
    for (final values in <List<String>?>[
      null, [], ['1', '2'], ['1, 2'], ['-1'], ['+1'], ['1.5'],
      ['2592001'], ['999999999999999999999999'], ['garbage'],
      ['Fri, 32 Dec 2026 12:00:00 GMT'],
      [HttpDate.format(now.add(const Duration(days: 31)))],
    ]) {
      expect(parseRetryAfter(values, now: now), isNull);
    }
  });

  test('transport classes stay distinct', () {
    final request = RequestOptions(path: 'synthetic');
    for (final entry in <DioExceptionType, Failure>{
      DioExceptionType.cancel: const CancelledFailure(),
      DioExceptionType.connectionTimeout: const TimeoutFailure(),
      DioExceptionType.sendTimeout: const TimeoutFailure(),
      DioExceptionType.receiveTimeout: const TimeoutFailure(),
      DioExceptionType.connectionError: const NetworkFailure(),
      DioExceptionType.badCertificate: const SecurityFailure(),
    }.entries) {
      expect(mapper.map(DioException(requestOptions: request, type: entry.key)), entry.value);
    }
    expect(mapper.map(DioException(requestOptions: request,
        type: DioExceptionType.connectionError, error: const HandshakeException())),
        const SecurityFailure());
    expect(mapper.map(DioException(requestOptions: request, error: const FormatException())),
        const InvalidResponseFailure());
    expect(() => mapper.map(DioException(requestOptions: request, error: StateError('synthetic'))),
        throwsStateError);
  });
}
