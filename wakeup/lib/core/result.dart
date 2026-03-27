/// Sealed Result type for type-safe error handling across the app.
/// Every service returns `Result<T>` instead of throwing exceptions.
///
/// Usage:
/// ```dart
/// final result = await routeService.getETA(origin, dest);
/// switch (result) {
///   case Success(:final data): print('ETA: $data seconds');
///   case Failure(:final error): print('Error: ${error.message}');
/// }
/// ```
library;

import 'package:wakeup/core/app_error.dart';

sealed class Result<T> {
  const Result();

  bool get isSuccess => this is Success<T>;
  bool get isFailure => this is Failure<T>;

  /// Maps the success value, passes through failures.
  Result<R> map<R>(R Function(T data) transform) {
    return switch (this) {
      Success(:final data) => Success(transform(data)),
      Failure(:final error) => Failure(error),
    };
  }

  /// Gets the value or a default.
  T getOrElse(T Function() fallback) {
    return switch (this) {
      Success(:final data) => data,
      Failure() => fallback(),
    };
  }

  /// Gets value or null.
  T? getOrNull() {
    return switch (this) {
      Success(:final data) => data,
      Failure() => null,
    };
  }
}

class Success<T> extends Result<T> {
  const Success(this.data);
  final T data;

  @override
  String toString() => 'Success($data)';
}

class Failure<T> extends Result<T> {
  const Failure(this.error);
  final AppError error;

  @override
  String toString() => 'Failure($error)';
}
