import '../failure/failure.dart';

/// The outcome of an operation that can fail in an expected way.
///
/// Unexpected programming errors remain errors; this type does not catch them.
sealed class Result<T> {
  const Result();

  const factory Result.ok(T value) = Ok<T>;
  const factory Result.error(Failure failure) = Err<T>;
}

/// A successful operation, including a nullable value when T permits it.
final class Ok<T> extends Result<T> {
  const Ok(this.value);

  final T value;
}

/// An expected failure with typed, safe diagnostic information.
final class Err<T> extends Result<T> {
  const Err(this.failure);

  final Failure failure;
}
