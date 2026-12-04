import '../result/result.dart';

/// An asynchronous operation boundary with explicit expected failures.
abstract interface class UseCase<T, P> {
  Future<Result<T>> call(P params);
}

/// A reactive operation boundary.
///
/// Choose Result<T> as the output type when recoverable failures are values.
/// Unexpected stream errors must remain observable to the consumer.
abstract interface class StreamUseCase<T, P> {
  Stream<T> call(P params);
}

/// Explicit input for a use case that does not require parameters.
final class NoParams {
  const NoParams();
}
