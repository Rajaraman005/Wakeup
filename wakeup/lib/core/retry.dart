/// Retry with exponential backoff utility.
/// Used by LocationService and RouteService for resilient API calls.
///
/// Example:
/// ```dart
/// final result = await retryWithBackoff(
///   () => routeService.getETA(origin, dest),
///   maxRetries: 3,
/// );
/// ```
library;

import 'dart:async';
import 'package:wakeup/core/app_logger.dart';

/// Retries [operation] with exponential backoff.
/// Starts at [initialDelay] and doubles each retry, capped at [maxDelay].
Future<T> retryWithBackoff<T>(
  Future<T> Function() operation, {
  int maxRetries = 3,
  Duration initialDelay = const Duration(seconds: 1),
  Duration maxDelay = const Duration(seconds: 30),
  String? operationName,
}) async {
  var delay = initialDelay;
  var attempt = 0;

  while (true) {
    try {
      attempt++;
      return await operation();
    } catch (e, stackTrace) {
      if (attempt >= maxRetries) {
        AppLogger.error(
          'Retry exhausted for ${operationName ?? 'operation'} '
          'after $attempt attempts',
          error: e,
          stackTrace: stackTrace,
        );
        rethrow;
      }

      AppLogger.warning(
        'Retry ${operationName ?? 'operation'}: '
        'attempt $attempt/$maxRetries, next in ${delay.inSeconds}s',
      );

      await Future.delayed(delay);
      delay = Duration(
        milliseconds: (delay.inMilliseconds * 2).clamp(0, maxDelay.inMilliseconds),
      );
    }
  }
}
