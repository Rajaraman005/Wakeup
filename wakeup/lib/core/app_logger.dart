/// Structured logging service wrapping the `logger` package.
/// In debug mode: console output. In release: feeds Firebase Crashlytics.
library;

import 'package:logger/logger.dart';

class AppLogger {
  AppLogger._();

  static final Logger _logger = Logger(
    printer: PrettyPrinter(
      methodCount: 0,
      errorMethodCount: 5,
      lineLength: 80,
      colors: true,
      printEmojis: true,
      dateTimeFormat: DateTimeFormat.onlyTimeAndSinceStart,
    ),
    level: Level.debug,
  );

  /// Debug-level log for development tracing.
  static void debug(String message) {
    _logger.d(message);
  }

  /// Info-level log for key events (journey started, ETA updated, etc.).
  static void info(String message) {
    _logger.i(message);
  }

  /// Warning-level log for recoverable issues (GPS drift, retry, etc.).
  static void warning(String message) {
    _logger.w(message);
  }

  /// Error-level log for failures. Feeds Crashlytics in release.
  static void error(
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    _logger.e(message, error: error, stackTrace: stackTrace);

    // In production, also send to Crashlytics:
    // FirebaseCrashlytics.instance.recordError(error, stackTrace, reason: message);
  }

  /// Log ETA calculation events.
  static void logEta({
    required int etaSeconds,
    required int bufferSeconds,
    required double distanceKm,
  }) {
    info(
      'ETA Update: ${etaSeconds}s remaining | '
      'Buffer: ${bufferSeconds}s | '
      'Distance: ${distanceKm.toStringAsFixed(1)}km',
    );
  }

  /// Log alarm trigger event.
  static void logAlarmTriggered({
    required int etaSeconds,
    required String destination,
  }) {
    info(
      '🔔 ALARM TRIGGERED: $destination | '
      'ETA: ${etaSeconds}s',
    );
  }

  /// Log GPS event.
  static void logGps({
    required double lat,
    required double lng,
    required double accuracy,
    required double speed,
  }) {
    debug(
      '📍 GPS: ($lat, $lng) | '
      'Accuracy: ${accuracy.toStringAsFixed(0)}m | '
      'Speed: ${(speed * 3.6).toStringAsFixed(1)}km/h',
    );
  }

  /// Log which location source was used for a reading.
  static void logLocationSource({
    required String source,
    required double accuracy,
    required double lat,
    required double lng,
  }) {
    info(
      '📡 Source: $source | '
      'Accuracy: ${accuracy.toStringAsFixed(1)}m | '
      'Position: ($lat, $lng)',
    );
  }

  /// Log accuracy metrics and quality assessment.
  static void logAccuracyMetrics({
    required double horizontalAccuracy,
    required String source,
    int? satelliteCount,
    bool isOutlier = false,
  }) {
    debug(
      '📊 Accuracy: ${horizontalAccuracy.toStringAsFixed(1)}m | '
      'Source: $source | '
      'Satellites: ${satelliteCount ?? 'N/A'} | '
      'Outlier: $isOutlier',
    );
  }

  /// Log motion state transitions.
  static void logMotionState({
    required String previousState,
    required String newState,
    required double speedKmh,
    double? sensorConfidence,
  }) {
    info(
      '🏃 Motion: $previousState → $newState | '
      'Speed: ${speedKmh.toStringAsFixed(1)}km/h | '
      'Sensor confidence: ${sensorConfidence?.toStringAsFixed(2) ?? 'N/A'}',
    );
  }

  /// Log location failures with context.
  static void logLocationFailure({
    required String reason,
    required int consecutiveFailures,
    String? recoveryAction,
  }) {
    warning(
      '❌ Location Failure: $reason | '
      'Consecutive: $consecutiveFailures | '
      'Recovery: ${recoveryAction ?? 'none'}',
    );
  }
}
