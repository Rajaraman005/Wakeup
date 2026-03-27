/// JourneyProvider — The central orchestrator.
/// Manages the full journey lifecycle: start → track → alarm → arrive.
/// Coordinates LocationService, RouteService, AlarmService, BackgroundService.
library;

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:wakeup/core/analytics_service.dart';
import 'package:wakeup/core/app_logger.dart';
import 'package:wakeup/core/result.dart';
import 'package:wakeup/models/journey.dart';
import 'package:wakeup/models/location_data.dart';
import 'package:wakeup/models/nearby_stop.dart';
import 'package:wakeup/services/alarm_service.dart';
import 'package:wakeup/services/background_service.dart';
import 'package:wakeup/services/location_repository.dart';
import 'package:wakeup/services/location_service.dart';
import 'package:wakeup/services/route_service.dart';

/// Global provider for journey state.
final journeyProvider =
    StateNotifierProvider<JourneyNotifier, Journey?>((ref) {
  return JourneyNotifier();
});

class JourneyNotifier extends StateNotifier<Journey?> {
  JourneyNotifier() : super(null);

  final LocationRepository _locationRepo = LocationRepositoryImpl();
  final RouteService _routeService = RouteService();
  final AlarmService _alarmService = AlarmService();

  StreamSubscription? _locationSubscription;
  Timer? _etaUpdateTimer;
  Timer? _stopCheckTimer;
  bool _hasRealOrigin = false; // false when using destination as fallback origin
  bool _isRecovering = false; // guard against double recovery

  /// ETA update interval — refreshes route every 60 seconds.
  static const Duration _etaUpdateInterval = Duration(seconds: 60);

  /// Interval for checking proximity to intermediate stops (battery-efficient).
  static const Duration _stopCheckInterval = Duration(seconds: 15);

  /// Initialize services. Call once at app start.
  /// Note: BackgroundService.initialize() is called in main() before runApp().
  Future<void> initialize() async {
    await _alarmService.initialize();

    // Check for recovered journey (app was killed)
    await _checkRecovery();
  }

  /// Start a new journey.
  Future<Result<bool>> startJourney({
    required LatLng destination,
    required String destinationName,
    required String destinationAddress,
    required int bufferMinutes,
    List<NearbyStop> intermediateStops = const [],
  }) async {
    AppLogger.info('🚀 Starting journey to $destinationName (buffer: ${bufferMinutes}m)');

    // Get current location — gracefully degrade if GPS is unavailable.
    // If all location sources fail, use the destination as a temporary
    // origin and auto-correct when GPS becomes available (Uber pattern).
    LatLng origin;
    final locationResult = await _locationRepo.getCurrentLocation();
    if (locationResult.isFailure) {
      AppLogger.warning(
        '📡 Origin unavailable — using destination as fallback origin. '
        'Will auto-correct when GPS activates.',
      );
      origin = destination; // Temporary — will be updated on first GPS fix
      _hasRealOrigin = false;
    } else {
      final currentLoc = (locationResult as Success).data;
      origin = LatLng(currentLoc.latitude, currentLoc.longitude);
      _hasRealOrigin = true;
    }

    // Set initial state
    state = Journey(
      origin: origin,
      destination: destination,
      destinationName: destinationName,
      destinationAddress: destinationAddress,
      bufferMinutes: bufferMinutes,
      currentPosition: origin,
      status: JourneyStatus.preparing,
      startTime: DateTime.now(),
      intermediateStops: intermediateStops,
    );

    // Fetch initial route
    final routeResult = await _routeService.getRoute(
      originLat: origin.latitude,
      originLng: origin.longitude,
      destLat: destination.latitude,
      destLng: destination.longitude,
    );

    switch (routeResult) {
      case Success(:final data):
        state = state!.copyWith(
          etaSeconds: data.etaSeconds,
          distanceMeters: data.distanceMeters,
          routePoints: data.polylinePoints,
          routePolyline: data.polyline,
          status: JourneyStatus.tracking,
        );
      case Failure(:final error):
        state = state!.copyWith(
          lastError: error.message,
          status: JourneyStatus.tracking, // Still track, will retry
          isOfflineMode: true,
        );
    }

    // Start background service (may fail if location permission not yet granted)
    try {
      await BackgroundService.startService(
        destLat: destination.latitude,
        destLng: destination.longitude,
        destName: destinationName,
        bufferMinutes: bufferMinutes,
      );
    } catch (e) {
      AppLogger.warning('⚠️ Background service failed to start: $e');
      // Non-fatal — journey can operate without foreground service
    }

    // Start location tracking (works even without GPS — uses degraded mode)
    await _locationRepo.startTracking();

    // Listen to position updates
    _locationSubscription = _locationRepo.locationStream.listen(
      _onLocationUpdate,
    );

    // Periodic ETA refresh
    _etaUpdateTimer = Timer.periodic(_etaUpdateInterval, (_) {
      _refreshETA();
    });

    // Periodic intermediate stop proximity checks (battery-efficient)
    if (intermediateStops.isNotEmpty) {
      _stopCheckTimer = Timer.periodic(_stopCheckInterval, (_) {
        _checkIntermediateStops();
      });
    }

    await AnalyticsService.logJourneyStarted(
      destination: destinationName,
      bufferMinutes: bufferMinutes,
    );

    return const Success(true);
  }

  /// Handle incoming location updates.
  void _onLocationUpdate(dynamic locationData) {
    if (state == null) return;

    // Support both LocationData and Position for backward compatibility
    final double lat;
    final double lng;
    final double speed;

    if (locationData is LocationData) {
      lat = locationData.latitude;
      lng = locationData.longitude;
      speed = locationData.speed;
    } else {
      lat = locationData.latitude as double;
      lng = locationData.longitude as double;
      speed = locationData.speed as double;
    }

    final currentPos = LatLng(lat, lng);

    state = state!.copyWith(
      currentPosition: currentPos,
      currentSpeedMps: speed,
    );

    // First real GPS fix — we now have a real origin
    if (!_hasRealOrigin) {
      _hasRealOrigin = true;
      AppLogger.info('📍 Real GPS fix acquired — origin corrected');
    }

    // Check route deviation
    if (state!.routePoints.isNotEmpty) {
      final deviation = _routeService.checkDeviation(
        currentPosition: currentPos,
        routePoints: state!.routePoints,
      );

      if (deviation != null) {
        AppLogger.warning('Route deviation: ${deviation.toStringAsFixed(0)}m → recalculating');
        _refreshETA(); // Will fetch new route
      }
    }

    // Update remaining distance (simple straight-line for between API calls)
    final straightLineDistance = LocationService.calculateDistance(
      lat,
      lng,
      state!.destination.latitude,
      state!.destination.longitude,
    );

    // If we have an ETA, check if we should update status
    if (state!.etaSeconds != null) {
      // Estimate ETA decay based on time passed
      final etaEstimate = state!.isOfflineMode
          ? _routeService.estimateETAOffline(
              distanceMeters: straightLineDistance,
              currentSpeedMps: speed,
            )
          : state!.etaSeconds!;

      _checkAlarmThreshold(etaEstimate);
    }

    // Update background notification
    BackgroundService.updateNotification(
      'ETA: ${state!.etaDisplay} • ${state!.distanceDisplay} remaining',
    );
  }

  /// Refresh ETA from the API.
  Future<void> _refreshETA() async {
    if (state == null || state!.currentPosition == null) return;

    final routeResult = await _routeService.getRoute(
      originLat: state!.currentPosition!.latitude,
      originLng: state!.currentPosition!.longitude,
      destLat: state!.destination.latitude,
      destLng: state!.destination.longitude,
    );

    switch (routeResult) {
      case Success(:final data):
        state = state!.copyWith(
          etaSeconds: data.etaSeconds,
          distanceMeters: data.distanceMeters,
          routePoints: data.polylinePoints,
          routePolyline: data.polyline,
          isOfflineMode: false,
          lastError: null,
        );

        _checkAlarmThreshold(data.etaSeconds);

        AppLogger.logEta(
          etaSeconds: data.etaSeconds,
          bufferSeconds: state!.bufferMinutes * 60,
          distanceKm: data.distanceMeters / 1000,
        );

      case Failure(:final error):
        AppLogger.warning('ETA refresh failed: ${error.message}');
        state = state!.copyWith(
          isOfflineMode: true,
          lastError: error.message,
        );

        // Fallback: estimate from distance and speed
        if (state!.currentPosition != null && state!.currentSpeedMps != null) {
          final distance = LocationService.calculateDistance(
            state!.currentPosition!.latitude,
            state!.currentPosition!.longitude,
            state!.destination.latitude,
            state!.destination.longitude,
          );
          final eta = _routeService.estimateETAOffline(
            distanceMeters: distance,
            currentSpeedMps: state!.currentSpeedMps!,
          );
          state = state!.copyWith(etaSeconds: eta);
          _checkAlarmThreshold(eta);
        }
    }
  }

  /// Check if we've hit the alarm threshold.
  void _checkAlarmThreshold(int etaSeconds) {
    if (state == null) return;
    if (state!.status == JourneyStatus.alarming) return; // Already alarming

    // SAFETY: Don't trigger alarm if we don't have a real GPS origin.
    // When origin = destination (fallback mode), ETA will be 0 — false alarm!
    if (!_hasRealOrigin) {
      AppLogger.debug('⏳ Alarm check skipped — waiting for real GPS fix');
      return;
    }

    final bufferSeconds = state!.bufferMinutes * 60;

    if (etaSeconds <= bufferSeconds) {
      state = state!.copyWith(
        status: JourneyStatus.approaching,
        etaSeconds: etaSeconds,
      );
      _triggerAlarm();
    }
  }

  /// Speed-adaptive proximity check for intermediate stops.
  /// Saves battery by running on a timer instead of every GPS update.
  void _checkIntermediateStops() {
    if (state == null || state!.currentPosition == null) return;

    final currentPos = state!.currentPosition!;
    final speedKmh = state!.speedKmh;

    // Dynamic threshold based on current speed
    final double thresholdMeters;
    if (speedKmh < 5) {
      thresholdMeters = 200; // Walking
    } else if (speedKmh < 80) {
      thresholdMeters = 500; // Vehicle / city
    } else {
      thresholdMeters = 1000; // Highway
    }

    final updatedStops = state!.intermediateStops.map((stop) {
      if (stop.isReached || !stop.isSelected) return stop;

      final distance = LocationService.calculateDistance(
        currentPos.latitude,
        currentPos.longitude,
        stop.lat,
        stop.lng,
      );

      if (distance <= thresholdMeters) {
        AppLogger.info('📍 Reached stop: ${stop.name} (${distance.toStringAsFixed(0)}m)');
        _alarmService.sendStopNotification(stop.name);
        return stop.copyWith(isReached: true);
      }
      return stop;
    }).toList();

    state = state!.copyWith(intermediateStops: updatedStops);
  }

  /// Trigger the alarm!
  Future<void> _triggerAlarm() async {
    if (state == null) return;

    state = state!.copyWith(status: JourneyStatus.alarming);

    await _alarmService.triggerAlarm(
      destination: state!.destinationName,
      etaMinutes: (state!.etaSeconds! / 60).ceil(),
    );
  }

  /// Manually test the alarm.
  Future<void> testAlarm() async {
    await _triggerAlarm();
  }

  /// Dismiss the alarm.
  Future<void> dismissAlarm() async {
    await _alarmService.stopAlarm();

    if (state != null) {
      state = state!.copyWith(status: JourneyStatus.arrived);
    }
  }

  /// Cancel the journey.
  Future<void> cancelJourney() async {
    AppLogger.info('❌ Journey cancelled');

    _locationSubscription?.cancel();
    _etaUpdateTimer?.cancel();
    _stopCheckTimer?.cancel();
    _locationRepo.stopTracking();
    await _alarmService.stopAlarm();
    await BackgroundService.stopService();

    if (state != null) {
      final duration = DateTime.now().difference(state!.startTime ?? DateTime.now());
      await AnalyticsService.logJourneyCompleted(
        durationMinutes: duration.inMinutes,
      );
    }

    state = null;
  }

  /// Check if app was killed and has an active journey to recover.
  Future<void> _checkRecovery() async {
    // Guard: don't recover if already tracking or mid-recovery
    if (state != null || _isRecovering) return;
    _isRecovering = true;

    try {
      final hasActive = await BackgroundService.hasActiveJourney();
      if (!hasActive) return;

      AppLogger.info('🔄 Recovering active journey...');

      final data = await BackgroundService.recoverJourneyData();
      if (data == null) return;

      final destLat = data['dest_lat'] as double?;
      final destLng = data['dest_lng'] as double?;
      final destName = data['dest_name'] as String?;
      final bufferMinutes = data['buffer_minutes'] as int?;

      if (destLat != null && destLng != null && destName != null && bufferMinutes != null) {
        await startJourney(
          destination: LatLng(destLat, destLng),
          destinationName: destName,
          destinationAddress: '', // Will be re-fetched
          bufferMinutes: bufferMinutes,
        );
      }
    } finally {
      _isRecovering = false;
    }
  }

  @override
  void dispose() {
    _locationSubscription?.cancel();
    _etaUpdateTimer?.cancel();
    _stopCheckTimer?.cancel();
    _locationRepo.dispose();
    _alarmService.dispose();
    super.dispose();
  }
}
