/// BackgroundService — Manages foreground service (Android) and
/// background location updates (iOS) so tracking survives:
/// - Screen off
/// - App minimized
/// - App killed (with limitations)
///
/// Android: Uses flutter_background_service as a Foreground Service
/// with a persistent notification.
///
/// iOS: Uses background location updates mode.
library;

import 'dart:async';
import 'dart:ui';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakeup/core/app_logger.dart';

class BackgroundService {
  BackgroundService._();

  static final FlutterBackgroundService _service = FlutterBackgroundService();

  /// Notification channel ID — must match between channel creation and service config.
  static const String _channelId = 'wakeup_tracking';
  static const String _channelName = 'Wake Up Tracking';
  static const int _notificationId = 888;

  /// Initialize the background service.
  /// Must be called once during app startup, BEFORE any service usage.
  static Future<void> initialize() async {
    // Step 1: Create the Android notification channel FIRST.
    // This MUST happen before configuring the background service,
    // otherwise Android 14+ will crash with
    // CannotPostForegroundServiceNotificationException.
    await _createNotificationChannel();

    // Step 2: Configure the background service.
    await _service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: _onStart,
        autoStart: false,
        isForegroundMode: true,
        autoStartOnBoot: false,
        notificationChannelId: _channelId,
        initialNotificationTitle: 'Wake Up',
        initialNotificationContent: 'Ready to track your journey',
        foregroundServiceNotificationId: _notificationId,
        foregroundServiceTypes: [AndroidForegroundType.location],
      ),
      iosConfiguration: IosConfiguration(
        autoStart: false,
        onForeground: _onStart,
        onBackground: _onIosBackground,
      ),
    );

    AppLogger.info('🔧 BackgroundService initialized');
  }

  /// Pre-create the notification channel on Android.
  /// This is critical for Android 14+ foreground services.
  static Future<void> _createNotificationChannel() async {
    final flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

    const channel = AndroidNotificationChannel(
      _channelId,
      _channelName,
      description: 'Shows tracking status while your journey is active',
      importance: Importance.low, // Low = no sound, just persistent icon
      enableVibration: false,
      playSound: false,
      showBadge: false,
    );

    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
  }

  /// Start the background service for tracking.
  static Future<void> startService({
    required double destLat,
    required double destLng,
    required String destName,
    required int bufferMinutes,
  }) async {
    // Persist journey data so the service can recover
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('dest_lat', destLat);
    await prefs.setDouble('dest_lng', destLng);
    await prefs.setString('dest_name', destName);
    await prefs.setInt('buffer_minutes', bufferMinutes);
    await prefs.setBool('journey_active', true);

    await _service.startService();
    AppLogger.info('▶️ Background service STARTED');
  }

  /// Stop the background service.
  static Future<void> stopService() async {
    _service.invoke('stop');

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('journey_active', false);

    AppLogger.info('⏹️ Background service STOPPED');
  }

  /// Update the foreground notification content.
  static void updateNotification(String content) {
    _service.invoke('updateNotification', {'content': content});
  }

  /// Check if an active journey was interrupted (app killed).
  static Future<bool> hasActiveJourney() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('journey_active') ?? false;
  }

  /// Recover journey data after app restart.
  static Future<Map<String, dynamic>?> recoverJourneyData() async {
    final prefs = await SharedPreferences.getInstance();
    final isActive = prefs.getBool('journey_active') ?? false;
    if (!isActive) return null;

    return {
      'dest_lat': prefs.getDouble('dest_lat'),
      'dest_lng': prefs.getDouble('dest_lng'),
      'dest_name': prefs.getString('dest_name'),
      'buffer_minutes': prefs.getInt('buffer_minutes'),
    };
  }
}

/// Entry point for the background service (runs in isolate).
@pragma('vm:entry-point')
Future<void> _onStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();

  if (service is AndroidServiceInstance) {
    service.on('setAsForeground').listen((_) {
      service.setAsForegroundService();
    });

    service.on('setAsBackground').listen((_) {
      service.setAsBackgroundService();
    });
  }

  // Handle stop command
  service.on('stop').listen((_) {
    service.stopSelf();
  });

  // Handle notification update
  service.on('updateNotification').listen((event) {
    if (service is AndroidServiceInstance) {
      service.setForegroundNotificationInfo(
        title: 'Wake Up — Tracking',
        content: event?['content'] as String? ?? 'Tracking your journey',
      );
    }
  });

  // Periodic heartbeat — the main tracking loop runs in the foreground app.
  // The background service just keeps the app alive.
  Timer.periodic(const Duration(seconds: 30), (timer) async {
    if (service is AndroidServiceInstance) {
      if (await service.isForegroundService()) {
        // Update notification timestamp to show service is alive
        service.setForegroundNotificationInfo(
          title: 'Wake Up — Tracking',
          content: 'Journey active • ${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}',
        );
      }
    }

    // Send heartbeat to foreground
    service.invoke('heartbeat', {
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  });
}

/// iOS background handler.
@pragma('vm:entry-point')
Future<bool> _onIosBackground(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  return true;
}
