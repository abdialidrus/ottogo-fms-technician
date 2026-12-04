/// Stable machine-readable codes. These are local domain codes, not backend
/// error codes or localized UI messages.
enum FailureCode {
  authentication('authentication'),
  inactiveAccount('inactive_account'),
  authService('auth_service'),
  authorization('authorization'),
  notFound('not_found'),
  conflict('conflict'),
  validation('validation'),
  rateLimit('rate_limit'),
  client('client'),
  server('server'),
  network('network'),
  timeout('timeout'),
  cancelled('cancelled'),
  security('security'),
  invalidResponse('invalid_response'),
  storage('storage'),
  invalidOperation('invalid_operation'),
  unexpected('unexpected');

  const FailureCode(this.value);

  final String value;
}

/// Expected operational failure. Never carries a raw exception, stack trace,
/// request body, credential or unrestricted diagnostic message.
///
/// Metadata is not automatically safe for display or logging. Data-boundary
/// mappers must normalize or sanitize it; presentation localizes [code].
sealed class Failure {
  const Failure(this.code);

  final FailureCode code;

  bool _sameDetails(Failure other) => true;
  int get _detailsHash => 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Failure &&
          runtimeType == other.runtimeType &&
          code == other.code &&
          _sameDetails(other);

  @override
  int get hashCode => Object.hash(runtimeType, code, _detailsHash);

  /// Intentionally excludes all metadata.
  @override
  String toString() => 'Failure(${code.value})';
}

final class AuthenticationFailure extends Failure {
  const AuthenticationFailure() : super(FailureCode.authentication);
}

final class AuthorizationFailure extends Failure {
  const AuthorizationFailure() : super(FailureCode.authorization);
}

final class NotFoundFailure extends Failure {
  const NotFoundFailure() : super(FailureCode.notFound);
}

final class ConflictFailure extends Failure {
  const ConflictFailure() : super(FailureCode.conflict);
}

/// Field-level errors. Both the map and its nested lists are defensive copies.
///
/// The data mapper owns validation and sanitization of keys and message values;
/// presentation must not blindly render raw backend strings.
final class ValidationFailure extends Failure {
  ValidationFailure(Map<String, List<String>> fieldErrors)
    : fieldErrors = Map<String, List<String>>.unmodifiable(
        fieldErrors.map(
          (key, values) => MapEntry(key, List<String>.unmodifiable(values)),
        ),
      ),
      super(FailureCode.validation);

  final Map<String, List<String>> fieldErrors;

  @override
  bool _sameDetails(Failure other) {
    if (other is! ValidationFailure ||
        fieldErrors.length != other.fieldErrors.length) {
      return false;
    }
    for (final entry in fieldErrors.entries) {
      final values = other.fieldErrors[entry.key];
      if (values == null || values.length != entry.value.length) {
        return false;
      }
      for (var i = 0; i < values.length; i++) {
        if (entry.value[i] != values[i]) {
          return false;
        }
      }
    }
    return true;
  }

  @override
  int get _detailsHash {
    final keys = fieldErrors.keys.toList()..sort();
    return Object.hashAll(
      keys.map((key) => Object.hash(key, Object.hashAll(fieldErrors[key]!))),
    );
  }
}

/// Optional Retry-After metadata, not a retry instruction or a timer.
final class RateLimitFailure extends Failure {
  RateLimitFailure({this.retryAfter}) : super(FailureCode.rateLimit) {
    final delay = retryAfter;
    if (delay != null &&
        (delay.isNegative || delay > const Duration(days: 30))) {
      throw ArgumentError('Retry-After is outside the supported range.');
    }
  }

  final Duration? retryAfter;

  @override
  bool _sameDetails(Failure other) =>
      other is RateLimitFailure && retryAfter == other.retryAfter;

  @override
  int get _detailsHash => Object.hash(retryAfter, 0);
}

/// A client-side HTTP rejection not covered by a more specific failure.
final class ClientFailure extends Failure {
  ClientFailure(this.statusCode) : super(FailureCode.client) {
    if (statusCode < 400 || statusCode > 499) {
      throw ArgumentError('Expected a 4xx status code.');
    }
  }

  final int statusCode;

  @override
  bool _sameDetails(Failure other) =>
      other is ClientFailure && statusCode == other.statusCode;

  @override
  int get _detailsHash => statusCode.hashCode;
}

/// An HTTP server error. No assumption that a mutation was not applied.
final class ServerFailure extends Failure {
  ServerFailure(this.statusCode) : super(FailureCode.server) {
    if (statusCode < 500 || statusCode > 599) {
      throw ArgumentError('Expected a 5xx status code.');
    }
  }

  final int statusCode;

  @override
  bool _sameDetails(Failure other) =>
      other is ServerFailure && statusCode == other.statusCode;

  @override
  int get _detailsHash => statusCode.hashCode;
}

final class NetworkFailure extends Failure {
  const NetworkFailure() : super(FailureCode.network);
}

final class TimeoutFailure extends Failure {
  const TimeoutFailure() : super(FailureCode.timeout);
}

final class CancelledFailure extends Failure {
  const CancelledFailure() : super(FailureCode.cancelled);
}

/// Certificate, origin, or transport security failure, not ordinary offline.
final class SecurityFailure extends Failure {
  const SecurityFailure() : super(FailureCode.security);
}

/// Response body or envelope does not satisfy the verified contract.
final class InvalidResponseFailure extends Failure {
  const InvalidResponseFailure() : super(FailureCode.invalidResponse);
}

final class StorageFailure extends Failure {
  const StorageFailure() : super(FailureCode.storage);
}

final class InvalidOperationFailure extends Failure {
  const InvalidOperationFailure() : super(FailureCode.invalidOperation);
}

/// Unknown *operational* failure only. Never a blanket catch for Dart errors.
final class UnexpectedFailure extends Failure {
  const UnexpectedFailure() : super(FailureCode.unexpected);
}

/// The documented FMS account or organization inactivity condition.
final class InactiveAccountFailure extends Failure {
  const InactiveAccountFailure() : super(FailureCode.inactiveAccount);
}

/// Legacy authentication server error where exact HTTP status was discarded.
/// Retire when the typed transport preserves the original validated status.
final class AuthServiceFailure extends Failure {
  const AuthServiceFailure() : super(FailureCode.authService);
}
