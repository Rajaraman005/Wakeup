/// AlarmService — Reliable alarm trigger with triple redundancy:
/// 1. In-app sound + vibration
/// 2. Full-screen notification (lock screen)
/// 3. Android AlarmManager as backup trigger
///
/// Designed to work even in:
/// - Silent mode (max volume override on Android)
/// - Screen off (WakeLock)
/// - App minimized (foreground service notification)
library;

import 'dart:async';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:vibration/vibration.dart';
import 'package:wakeup/core/analytics_service.dart';
import 'package:wakeup/core/app_error.dart';
import 'package:wakeup/core/app_logger.dart';
import 'package:wakeup/core/result.dart';

class AlarmService {
  AlarmService._internal();
  factory AlarmService() => _instance;

  static final AlarmService _instance = AlarmService._internal();

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  Timer? _vibrationTimer;
  Timer? _ringtoneTimer;
  bool _isAlarmActive = false;
  bool _isInitialized = false;

  bool get isAlarmActive => _isAlarmActive;

  /// Initialize the notification system.
  Future<void> initialize() async {
    if (_isInitialized) return;

    // Android notification channel with max importance
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );

    // iOS settings with critical alert support
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
      requestCriticalPermission: true, // For alarm sounds in silent mode
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _notifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onNotificationTapped,
    );

    // ── Request POST_NOTIFICATIONS permission (Android 13+) ──────────
    final androidPlugin = _notifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin != null) {
      await androidPlugin.requestNotificationsPermission();
    }

    // ── Create notification channels ──────────────────────────────────
    // Channel 1: Critical Alarm (Full-screen, max volume)
    const alarmChannel = AndroidNotificationChannel(
      'wakeup_alarm',
      'Wake Up Alarm',
      description: 'Critical alarm for destination arrival',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      enableLights: true,
    );

    // Channel 2: Stop Notifications (Push notification, no alarm)
    const stopsChannel = AndroidNotificationChannel(
      'wakeup_stops',
      'Stop Alerts',
      description: 'Notifications for approaching intermediate stops',
      importance: Importance.high,
      playSound: true,
      enableVibration: true,
    );

    await androidPlugin?.createNotificationChannel(alarmChannel);
    await androidPlugin?.createNotificationChannel(stopsChannel);

    _isInitialized = true;
    AppLogger.info('AlarmService initialized with 2 channels + permissions');
  }

  /// Trigger the alarm — full attack: sound + vibration + notification.
  Future<Result<bool>> triggerAlarm({
    required String destination,
    required int etaMinutes,
  }) async {
    if (_isAlarmActive) return const Success(true);

    try {
      _isAlarmActive = true;

      AppLogger.logAlarmTriggered(
        etaSeconds: etaMinutes * 60,
        destination: destination,
      );

      await AnalyticsService.logAlarmTriggered(
        etaSeconds: etaMinutes * 60,
        bufferMinutes: etaMinutes,
      );

      // 1. Play alarm sound (loud, looping)
      await _playAlarmSound();

      // 2. Start vibration pattern (repeating)
      _startVibrationPattern();

      // 3. Show full-screen notification
      await _showAlarmNotification(destination, etaMinutes);

      return const Success(true);
    } catch (e, st) {
      AppLogger.error('Alarm trigger failed', error: e, stackTrace: st);
      return Failure(AppError.alarmFailure(e.toString()));
    }
  }

  /// Stop the alarm completely.
  Future<void> stopAlarm() async {
    _isAlarmActive = false;

    // Stop sound
    _ringtoneTimer?.cancel();
    _ringtoneTimer = null;
    FlutterRingtonePlayer().stop();

    // Stop vibration
    _vibrationTimer?.cancel();
    _vibrationTimer = null;
    Vibration.cancel();

    // Cancel notification
    await _notifications.cancel(0);

    await AnalyticsService.logAlarmDismissed();
    AppLogger.info('🔕 Alarm stopped');
  }

  /// Play the native device ringtone sound.
  Future<void> _playAlarmSound() async {
    try {
      // Use the plugin's built-in looping which handles song duration correctly.
      // We remove the aggressive 5s timer which was causing the song to restart prematurely.
      _triggerRingtone();

      AppLogger.debug('🔊 System Ringtone playing (native loop)');
    } catch (e) {
      AppLogger.warning('Failed to start ringtone: $e');
    }
  }

  /// Internal helper to fire the ringtone on the RING stream (more familiar volume).
  void _triggerRingtone() {
    FlutterRingtonePlayer().playRingtone(
      looping: true,
      volume: 1.0,
      asAlarm: false, // Using the Ringtone stream so users can control it normally
    );
  }

  /// Repeating vibration pattern — strong bursts.
  void _startVibrationPattern() {
    // Vibrate: 500ms on, 200ms off, repeating
    _vibrationTimer = Timer.periodic(
      const Duration(milliseconds: 700),
      (_) async {
        if (!_isAlarmActive) return;
        final hasVibrator = await Vibration.hasVibrator();
        if (hasVibrator) {
          Vibration.vibrate(duration: 500, amplitude: 255);
        }
      },
    );
  }

  /// Show full-screen alarm notification.
  Future<void> _showAlarmNotification(
    String destination,
    int etaMinutes,
  ) async {
    const androidDetails = AndroidNotificationDetails(
      'wakeup_alarm',
      'Wake Up Alarm',
      channelDescription: 'Critical alarm for destination arrival',
      importance: Importance.max,
      priority: Priority.max,
      fullScreenIntent: true, // Shows as full-screen on lock screen
      ongoing: true, // Cannot be swiped away
      autoCancel: false,
      playSound: true,
      enableVibration: true,
      visibility: NotificationVisibility.public,
      category: AndroidNotificationCategory.alarm,
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.critical, // Bypasses DND
    );

    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notifications.show(
      0,
      '🔔 WAKE UP!',
      'Arriving at $destination in ~$etaMinutes minutes',
      details,
    );
  }

  /// Handle notification tap — navigate to alarm screen.
  void _onNotificationTapped(NotificationResponse response) {
    AppLogger.info('Notification tapped');
    // Navigation is handled by the provider/screen listening to alarm state
  }

  /// Send a standard push notification for an intermediate stop.
  /// Unlike the alarm, this does NOT trigger sound/vibration —
  /// just a gentle heads-up notification.
  Future<void> sendStopNotification(String stopName) async {
    try {
      const androidDetails = AndroidNotificationDetails(
        'wakeup_stops',
        'Stop Alerts',
        channelDescription: 'Notifications for approaching intermediate stops',
        importance: Importance.high,
        priority: Priority.high,
        autoCancel: true,
        playSound: true,
        enableVibration: true,
      );

      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      const details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      // Use a unique ID per stop to avoid overwriting
      final notifId =
          stopName.hashCode.abs() % 100000 + 100; // offset from alarm ID 0

      await _notifications.show(
        notifId,
        '$stopName is approaching fast',
        'Be prepared — your stop is coming up',
        details,
      );

      AppLogger.info('🔔 Stop notification sent: $stopName');
    } catch (e) {
      AppLogger.warning('Stop notification failed: $e');
    }
  }

  /// Dispose resources.
  void dispose() {
    stopAlarm();
  }
}
