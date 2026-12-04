import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';

void main() {
  test('all failure variants have unique stable local codes', () {
    final failures = <Failure>[
      const AuthenticationFailure(),
      const InactiveAccountFailure(),
      const AuthServiceFailure(),
      const AuthorizationFailure(),
      const NotFoundFailure(),
      const ConflictFailure(),
      ValidationFailure({}),
      RateLimitFailure(),
      ClientFailure(400),
      ServerFailure(500),
      const NetworkFailure(),
      const TimeoutFailure(),
      const CancelledFailure(),
      const SecurityFailure(),
      const InvalidResponseFailure(),
      const StorageFailure(),
      const InvalidOperationFailure(),
      const UnexpectedFailure(),
    ];
    expect(failures.map((failure) => failure.code).toSet(), FailureCode.values.toSet());
    expect(
      failures.map((failure) => failure.code.value).toList(),
      [
        'authentication', 'inactive_account', 'auth_service', 'authorization', 'not_found', 'conflict',
        'validation', 'rate_limit', 'client', 'server', 'network',
        'timeout', 'cancelled', 'security', 'invalid_response',
        'storage', 'invalid_operation', 'unexpected',
      ],
    );
    expect(failures.toSet(), hasLength(failures.length));
  });

  test('stateless failures have value equality and distinct semantics', () {
    final first = <Failure>[const NetworkFailure()].single;
    final second = <Failure>[const NetworkFailure()].single;
    expect(first, second);
    expect(first.hashCode, second.hashCode);
    expect(first, isNot(const TimeoutFailure()));
    expect(const SecurityFailure(), isNot(const NetworkFailure()));
    expect(const AuthorizationFailure(), isNot(const AuthenticationFailure()));
  });

  test('validation failure defensively copies both collection levels', () {
    final messages = ['required'];
    final input = {'reading': messages};
    final failure = ValidationFailure(input);
    messages.add('changed');
    input['volume'] = ['invalid'];
    expect(failure.fieldErrors, {'reading': ['required']});
    expect(
      () => failure.fieldErrors['new'] = ['invalid'],
      throwsUnsupportedError,
    );
    expect(
      () => failure.fieldErrors['reading']!.add('changed'),
      throwsUnsupportedError,
    );
  });

  test('validation equality and hashing ignore map insertion order', () {
    final a = ValidationFailure({
      'volume': ['required', 'numeric'],
      'reading': ['invalid'],
    });
    final b = ValidationFailure({
      'reading': ['invalid'],
      'volume': ['required', 'numeric'],
    });
    expect(a, b);
    expect(b, a);
    expect(a.hashCode, b.hashCode);
    expect({a, b}, hasLength(1));
  });

  test('validation equality distinguishes keys, list contents and order', () {
    final a = ValidationFailure({'a': ['one', 'two']});
    final different = [
      ValidationFailure({'b': ['one', 'two']}),
      ValidationFailure({'a': ['one']}),
      ValidationFailure({'a': ['two', 'one']}),
      ValidationFailure({'a': ['one', 'three']}),
      ValidationFailure({'a': ['one', 'two'], 'b': []}),
    ];
    for (final other in different) {
      expect(a, isNot(other));
      expect(other, isNot(a));
    }
    expect(ValidationFailure({}), ValidationFailure({}));
  });

  test('rate-limit metadata distinguishes missing, zero and positive delay', () {
    final missing = RateLimitFailure();
    final zero = RateLimitFailure(retryAfter: Duration.zero);
    final positive = RateLimitFailure(retryAfter: const Duration(seconds: 30));
    final equivalent = RateLimitFailure(retryAfter: const Duration(seconds: 30));
    expect(missing, RateLimitFailure());
    expect(missing.hashCode, RateLimitFailure().hashCode);
    expect(missing, isNot(zero));
    expect(zero, isNot(positive));
    expect(positive, equivalent);
    expect(positive.hashCode, equivalent.hashCode);
    expect(
      RateLimitFailure(retryAfter: const Duration(days: 30)).retryAfter,
      const Duration(days: 30),
    );
  });

  test('invalid retry-after metadata is rejected at runtime', () {
    expect(
      () => RateLimitFailure(retryAfter: const Duration(seconds: -1)),
      throwsArgumentError,
    );
    expect(
      () => RateLimitFailure(retryAfter: const Duration(days: 30, seconds: 1)),
      throwsArgumentError,
    );
  });

  test('HTTP metadata participates in equality and validates ranges', () {
    expect(ClientFailure(400), ClientFailure(400));
    expect(ClientFailure(400).hashCode, ClientFailure(400).hashCode);
    expect(ClientFailure(400), isNot(ClientFailure(499)));
    expect(ServerFailure(500), ServerFailure(500));
    expect(ServerFailure(500).hashCode, ServerFailure(500).hashCode);
    expect(ServerFailure(500), isNot(ServerFailure(599)));
    expect(ClientFailure(499).statusCode, 499);
    expect(ServerFailure(599).statusCode, 599);
    for (final status in [399, 500]) {
      expect(() => ClientFailure(status), throwsArgumentError);
    }
    for (final status in [499, 600]) {
      expect(() => ServerFailure(status), throwsArgumentError);
    }
  });

  test('diagnostics omit field names, messages and structured metadata', () {
    final failure = ValidationFailure({
      'synthetic-private-field': ['synthetic-private-value'],
    });
    expect(failure.toString(), 'Failure(validation)');
    expect(RateLimitFailure(retryAfter: const Duration(seconds: 37)).toString(),
        'Failure(rate_limit)');
    expect(ServerFailure(503).toString(), 'Failure(server)');
  });
}
