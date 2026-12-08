import 'package:cadence_tasks/core/domain/failure.dart';

sealed class Result<T> {
  const Result();
}

final class Success<T> extends Result<T> {
  const Success(this.value);

  final T value;
}

final class FailureResult<T> extends Result<T> {
  const FailureResult(this.failure);

  final Failure failure;
}

final class Unit {
  const Unit._();

  static const value = Unit._();
}

extension ResultValue<T> on Result<T> {
  /// Returns the success value, or throws a [StateError] with the failure
  /// message. Use it where a failure is a programming or configuration error.
  T getOrThrow() {
    return switch (this) {
      Success<T>(:final value) => value,
      FailureResult<T>(:final failure) => throw StateError(failure.message),
    };
  }
}
