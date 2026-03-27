/// Analytics service wrapping Firebase Analytics.
/// Tracks key journey events for product insights.
library;

import 'package:wakeup/core/app_logger.dart';

// import 'package:firebase_analytics/firebase_analytics.dart';

class AnalyticsService {
  AnalyticsService._();

  // static final FirebaseAnalytics _analytics = FirebaseAnalytics.instance;

  /// Log when user starts a journey.
  static Future<void> logJourneyStarted({
    required String destination,
    required int bufferMinutes,
  }) async {
    AppLogger.info('📊 Analytics: journey_started → $destination, buffer: ${bufferMinutes}m');
    // await _analytics.logEvent(
    //   name: 'journey_started',
    //   parameters: {
    //     'destination': destination,
    //     'buffer_minutes': bufferMinutes,
    //   },
    // );
  }

  /// Log when journey is completed normally.
  static Future<void> logJourneyCompleted({
    required int durationMinutes,
  }) async {
    AppLogger.info('📊 Analytics: journey_completed, duration: ${durationMinutes}m');
    // await _analytics.logEvent(
    //   name: 'journey_completed',
    //   parameters: {'duration_minutes': durationMinutes},
    // );
  }

  /// Log when alarm is triggered.
  static Future<void> logAlarmTriggered({
    required int etaSeconds,
    required int bufferMinutes,
  }) async {
    AppLogger.info('📊 Analytics: alarm_triggered, ETA: ${etaSeconds}s');
    // await _analytics.logEvent(
    //   name: 'alarm_triggered',
    //   parameters: {
    //     'eta_seconds': etaSeconds,
    //     'buffer_minutes': bufferMinutes,
    //   },
    // );
  }

  /// Log alarm dismissal.
  static Future<void> logAlarmDismissed() async {
    AppLogger.info('📊 Analytics: alarm_dismissed');
    // await _analytics.logEvent(name: 'alarm_dismissed');
  }

  /// Log route deviation detected.
  static Future<void> logRouteDeviation({
    required double deviationMeters,
  }) async {
    AppLogger.info('📊 Analytics: route_deviation, ${deviationMeters.toStringAsFixed(0)}m');
    // await _analytics.logEvent(
    //   name: 'route_deviation',
    //   parameters: {'deviation_meters': deviationMeters},
    // );
  }

  /// Log GPS failure.
  static Future<void> logGpsFailure({
    required String reason,
  }) async {
    AppLogger.warning('📊 Analytics: gps_failure → $reason');
    // await _analytics.logEvent(
    //   name: 'gps_failure',
    //   parameters: {'reason': reason},
    // );
  }

  /// Log ETA calculation error.
  static Future<void> logEtaError({
    required String reason,
  }) async {
    AppLogger.warning('📊 Analytics: eta_error → $reason');
    // await _analytics.logEvent(
    //   name: 'eta_error',
    //   parameters: {'reason': reason},
    // );
  }
}
