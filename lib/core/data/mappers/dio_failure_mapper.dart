import 'dart:io';

import 'package:dio/dio.dart';

import '../../domain/failure/failure.dart';
import '../../network/dio_factory.dart';

/// Generic transport mapping. Feature-specific business error semantics
/// (for example inactive account) remain the responsibility of their adapters.
final class DioFailureMapper {
  DioFailureMapper({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  Failure map(
    DioException exception, {
    Set<String> allowedValidationFields = const <String>{},
  }) {
    final cause = exception.error;
    // Security failures are not connectivity failures, even if wrapped by Dio.
    if (cause is ApiSecurityViolation ||
        cause is TlsException ||
        exception.type == DioExceptionType.badCertificate) {
      return const SecurityFailure();
    }
    // Never disguise programming errors as expected operational failures.
    if (cause is Error) {
      Error.throwWithStackTrace(cause, exception.stackTrace);
    }
    switch (exception.type) {
      case DioExceptionType.cancel:
        return const CancelledFailure();
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const TimeoutFailure();
      case DioExceptionType.connectionError:
        return const NetworkFailure();
      case DioExceptionType.badCertificate:
        return const SecurityFailure();
      case DioExceptionType.badResponse:
        final response = exception.response;
        final status = response?.statusCode;
        if (status == null) {
          return const InvalidResponseFailure();
        }
        switch (status) {
          case 401:
            return const AuthenticationFailure();
          case 403:
            return const AuthorizationFailure();
          case 404:
            return const NotFoundFailure();
          case 409:
            return const ConflictFailure();
          case 422:
            return ValidationFailure(
              _validationFields(response?.data, allowedValidationFields),
            );
          case 429:
            return RateLimitFailure(
              retryAfter: parseRetryAfter(
                response?.headers['retry-after'],
                now: _clock(),
              ),
            );
        }
        if (status >= 400 && status <= 499) {
          return ClientFailure(status);
        }
        if (status >= 500 && status <= 599) {
          return ServerFailure(status);
        }
        return const InvalidResponseFailure();
      case DioExceptionType.unknown:
        if (cause is FormatException) {
          return const InvalidResponseFailure();
        }
        if (cause is SocketException) {
          return const NetworkFailure();
        }
        return const UnexpectedFailure();
    }
  }
}

/// Only known field names are retained, and raw server messages are replaced
/// by a stable local code. No Laravel envelope is assumed for every endpoint.
Map<String, List<String>> _validationFields(
  Object? body,
  Set<String> allowed,
) {
  if (body is! Map<String, dynamic>) {
    return const <String, List<String>>{};
  }
  final errors = body['errors'];
  if (errors is! Map<String, dynamic>) {
    return const <String, List<String>>{};
  }
  return <String, List<String>>{
    for (final key in allowed)
      if (errors[key] case final List<dynamic> values)
        if (values.any((value) => value is String && value.trim().isNotEmpty))
          key: const <String>['invalid'],
  };
}

/// A single integer-second value or HTTP date, bounded to 30 days.
/// Invalid/duplicate/excessive values are absent, past dates become zero.
/// This function does not schedule or authorize retries.
Duration? parseRetryAfter(List<String>? values, {required DateTime now}) {
  if (values == null || values.length != 1) {
    return null;
  }
  final raw = values.single.trim();
  const maximum = Duration(days: 30);
  if (RegExp(r'^[0-9]+$').hasMatch(raw)) {
    final seconds = int.tryParse(raw);
    if (seconds == null || seconds > maximum.inSeconds) {
      return null;
    }
    return Duration(seconds: seconds);
  }
  // A combined header or arbitrary string must not become a delay.
  if (!RegExp(
    r'^(Mon|Tue|Wed|Thu|Fri|Sat|Sun), [0-9]{2} '
    r'(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) '
    r'[0-9]{4} [0-9]{2}:[0-9]{2}:[0-9]{2} GMT$',
  ).hasMatch(raw)) {
    return null;
  }
  try {
    final date = HttpDate.parse(raw);
    // Reject normalized impossible dates and incorrect weekday.
    if (HttpDate.format(date) != raw) {
      return null;
    }
    final delay = date.difference(now.toUtc());
    if (delay.isNegative) {
      return Duration.zero;
    }
    return delay <= maximum ? delay : null;
  } on FormatException {
    return null;
  } on HttpException {
    return null;
  }
}
