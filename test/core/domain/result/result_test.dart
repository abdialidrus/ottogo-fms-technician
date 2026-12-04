import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';

String describeResult(Result<int> result) => switch (result) {
  Ok<int>(:final value) => 'value:$value',
  Err<int>(:final failure) => failure.code.value,
};

void main() {
  test('success and failure are exhaustively distinguishable', () {
    expect(describeResult(const Result<int>.ok(42)), 'value:42');
    expect(
      describeResult(const Result<int>.error(NetworkFailure())),
      'network',
    );
  });

  test('nullable success remains distinct from a failure', () {
    const Result<String?> result = Result.ok(null);
    expect(result, isA<Ok<String?>>());
    expect((result as Ok<String?>).value, isNull);
    expect(
      const Result<String?>.error(const CancelledFailure()),
      isA<Err<String?>>(),
    );
  });

  test('result preserves typed value or failure without wrapping exceptions', () {
    final failure = ValidationFailure({
      'reading': ['invalid'],
    });
    final result = Result<int>.error(failure);
    expect((result as Err<int>).failure, same(failure));
    final value = Object();
    expect((Result<Object>.ok(value) as Ok<Object>).value, same(value));
  });

  test('default diagnostics do not dump successful payloads', () {
    const result = Result<String>.ok('synthetic-sensitive-value');
    expect(result.toString(), isNot(contains('synthetic-sensitive-value')));
  });
}
