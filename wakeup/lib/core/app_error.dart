/// Typed application errors with user-friendly messages.
/// Each error type maps to a specific UI state for graceful degradation.
library;

enum ErrorType {
  noGps,
  noInternet,
  apiFailure,
  permissionDenied,
  routeNotFound,
  locationTimeout,
  alarmFailure,
  locationServiceDisabled,
  airplaneMode,
  sensorUnavailable,
  unknown,
}

class AppError {
  const AppError({
    required this.type,
    required this.message,
    this.technicalDetail,
    this.stackTrace,
  });

  /// Factory constructors for common errors.
  factory AppError.noGps() => const AppError(
        type: ErrorType.noGps,
        message: 'GPS is not available. Please enable location services.',
      );

  factory AppError.noInternet() => const AppError(
        type: ErrorType.noInternet,
        message: 'No internet connection. Using cached route.',
      );

  factory AppError.apiFailure(String message, [String? detail]) => AppError(
        type: ErrorType.apiFailure,
        message: message,
        technicalDetail: detail,
      );

  factory AppError.permissionDenied() => const AppError(
        type: ErrorType.permissionDenied,
        message: 'Location permission is required for tracking.',
      );

  factory AppError.routeNotFound() => const AppError(
        type: ErrorType.routeNotFound,
        message: 'Could not find a route to the destination.',
      );

  factory AppError.locationTimeout() => const AppError(
        type: ErrorType.locationTimeout,
        message: 'Location request timed out. Retrying...',
      );

  factory AppError.alarmFailure(String detail) => AppError(
        type: ErrorType.alarmFailure,
        message: 'Failed to trigger alarm.',
        technicalDetail: detail,
      );

  factory AppError.unknown(String detail, [StackTrace? trace]) => AppError(
        type: ErrorType.unknown,
        message: 'An unexpected error occurred.',
        technicalDetail: detail,
        stackTrace: trace,
      );

  factory AppError.locationServiceDisabled() => const AppError(
        type: ErrorType.locationServiceDisabled,
        message: 'Location services are disabled. Please enable GPS.',
      );

  factory AppError.airplaneMode() => const AppError(
        type: ErrorType.airplaneMode,
        message: 'Device is in airplane mode. No location sources available.',
      );

  factory AppError.sensorUnavailable(String sensor) => AppError(
        type: ErrorType.sensorUnavailable,
        message: '$sensor sensor is unavailable on this device.',
      );

  final ErrorType type;
  final String message;
  final String? technicalDetail;
  final StackTrace? stackTrace;

  @override
  String toString() => 'AppError($type: $message)';
}
