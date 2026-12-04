import 'failure/failure.dart';
import 'result/result.dart';

/// Internal bridge for existing traversal algorithms that use exceptions.
/// Only expected typed failures are wrapped; programming errors propagate.
final class ReadFailureBridge implements Exception {
  const ReadFailureBridge(this.failure);
  final Failure failure;
}

T unwrapRead<T>(Result<T> result) => switch (result) {
  Ok<T>(:final value) => value,
  Err<T>(:final failure) => throw ReadFailureBridge(failure),
};
