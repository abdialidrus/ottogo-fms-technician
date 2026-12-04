import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/domain/usecase/usecase.dart';

final class _ReadValue implements UseCase<int, int> {
  @override
  Future<Result<int>> call(int params) async {
    if (params < 0) {
      return const Result.error(InvalidOperationFailure());
    }
    return Result.ok(params);
  }
}

final class _BrokenOperation implements UseCase<int, NoParams> {
  @override
  Future<Result<int>> call(NoParams params) async {
    throw StateError('synthetic programming error');
  }
}

final class _ObserveValues implements StreamUseCase<Result<int>, NoParams> {
  @override
  Stream<Result<int>> call(NoParams params) async* {
    yield const Result.ok(1);
    yield const Result.error(NetworkFailure());
    yield const Result.ok(2);
  }
}

final class _BrokenStream implements StreamUseCase<int, NoParams> {
  @override
  Stream<int> call(NoParams params) async* {
    yield 1;
    throw StateError('synthetic stream error');
  }
}

void main() {
  test('use case returns success or expected failure as a value', () async {
    final UseCase<int, int> read = _ReadValue();
    final success = await read(3);
    final failure = await read(-1);
    expect((success as Ok<int>).value, 3);
    expect((failure as Err<int>).failure, const InvalidOperationFailure());
  });

  test('unexpected programming errors remain observable', () async {
    await expectLater(
      _BrokenOperation()(const NoParams()),
      throwsA(isA<StateError>()),
    );
  });

  test('recoverable stream failures are values and do not end observation', () async {
    final values = await _ObserveValues()(const NoParams()).toList();
    expect(values, hasLength(3));
    expect((values[0] as Ok<int>).value, 1);
    expect((values[1] as Err<int>).failure, const NetworkFailure());
    expect((values[2] as Ok<int>).value, 2);
  });

  test('unexpected stream error is observable as an error event', () async {
    await expectLater(
      _BrokenStream()(const NoParams()),
      emitsInOrder(<Object>[1, emitsError(isA<StateError>()), emitsDone]),
    );
  });
}
