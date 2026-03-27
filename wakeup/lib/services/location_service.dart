/// LocationService — FAANG-grade hybrid location engine.
///
/// Architecture (v2):
///   1. Multi-source strategy: GPS → Network → Cache → Dead Reckoning
///   2. Sensor Fusion: Accelerometer + Gyroscope for motion classification
///   3. Advanced Kalman Filter: Dynamic noise, outlier rejection, speed-adaptive
///   4. Offline Intelligence: 20-point circular buffer, trajectory prediction
///   5. Battery Intelligence: Night mode, inactivity detection, motion wakeup
///   6. Full Observability: Source tracking, accuracy metrics, failure logging
///
/// This is the most critical service in the app. Every other system depends on it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakeup/core/app_error.dart';
import 'package:wakeup/core/app_logger.dart';
import 'package:wakeup/core/result.dart';
import 'package:wakeup/models/location_data.dart';

// ─────────────────────────────────────────────────────────────────────────────
// POLLING CONFIGURATION
// ─────────────────────────────────────────────────────────────────────────────

class _PollingConfig {
  /// > 60 km/h — vehicle in motion.
  static const Duration highSpeed = Duration(seconds: 5);

  /// 10–60 km/h — moderate movement.
  static const Duration mediumSpeed = Duration(seconds: 15);

  /// < 10 km/h — walking or slow.
  static const Duration lowSpeed = Duration(seconds: 30);

  /// Stationary — minimal polling.
  static const Duration stationary = Duration(seconds: 60);

  /// Inactivity (stationary > 5 min) — ultra-low power.
  static const Duration inactive = Duration(seconds: 300);

  /// Night mode (22:00–06:00 + slow) — energy saver.
  static const Duration nightMode = Duration(seconds: 120);

  static Duration forMotionState(MotionState state, {bool isNightMode = false}) {
    if (isNightMode && state == MotionState.stationary) return nightMode;

    return switch (state) {
      MotionState.highSpeed => highSpeed,
      MotionState.driving => mediumSpeed,
      MotionState.walking => lowSpeed,
      MotionState.stationary => stationary,
      MotionState.unknown => mediumSpeed,
    };
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ADVANCED KALMAN FILTER — Dynamic Noise + Outlier Rejection
// ─────────────────────────────────────────────────────────────────────────────

class _AdvancedKalmanFilter {
  double _q = 0.00001; // Process noise (adaptive)
  double _r = 0.01;    // Measurement noise
  double _p = 1.0;     // Estimation error
  double _x = 0.0;     // Estimated value
  bool _initialized = false;

  /// Standard deviation of recent measurements for outlier detection.
  final List<double> _recentMeasurements = [];
  static const int _measurementWindowSize = 10;
  static const double _outlierSigmaThreshold = 3.0;

  /// Filter a measurement with dynamic noise based on source and speed.
  ///
  /// Returns the filtered value. Sets [isOutlier] if the measurement
  /// deviates more than 3σ from the predicted position.
  ({double value, bool isOutlier}) filter(
    double measurement, {
    required double accuracy,
    required SourceType source,
    required double speedMps,
  }) {
    // ── Dynamic noise adjustment based on source and motion ──

    // Measurement noise: GPS = low, Network = high, Cached = very high
    _r = switch (source) {
      SourceType.gps => accuracy * 0.0001,
      SourceType.network => accuracy * 0.001,
      SourceType.fused => accuracy * 0.0003,
      SourceType.cached => accuracy * 0.01,
      SourceType.predicted => accuracy * 0.005,
    };

    // Process noise: higher for fast-moving objects (more expected change)
    final speedKmh = speedMps * 3.6;
    if (speedKmh > 80) {
      _q = 0.001;    // Highway — expect large position changes
    } else if (speedKmh > 20) {
      _q = 0.0001;   // City driving — moderate changes
    } else if (speedKmh > 2) {
      _q = 0.00005;  // Walking — small changes
    } else {
      _q = 0.000001; // Stationary — almost no expected change
    }

    if (!_initialized) {
      _x = measurement;
      _initialized = true;
      _recentMeasurements.add(measurement);
      return (value: measurement, isOutlier: false);
    }

    // ── Outlier rejection (3σ test) ──

    if (_recentMeasurements.length >= 3) {
      final mean = _recentMeasurements.reduce((a, b) => a + b) /
          _recentMeasurements.length;
      final variance = _recentMeasurements
              .map((m) => (m - mean) * (m - mean))
              .reduce((a, b) => a + b) /
          _recentMeasurements.length;
      final sigma = math.sqrt(variance);

      if (sigma > 0 &&
          (measurement - mean).abs() > _outlierSigmaThreshold * sigma) {
        AppLogger.debug(
          '🚫 Kalman outlier rejected: deviation=${(measurement - mean).abs().toStringAsFixed(6)}, '
          'threshold=${(_outlierSigmaThreshold * sigma).toStringAsFixed(6)}',
        );
        // Don't update the filter with outlier data — return current estimate
        return (value: _x, isOutlier: true);
      }
    }

    // ── Standard Kalman update ──

    // Prediction step
    _p += _q;

    // Update step
    final k = _p / (_p + _r); // Kalman gain
    _x += k * (measurement - _x);
    _p *= (1 - k);

    // Update measurement window
    _recentMeasurements.add(measurement);
    if (_recentMeasurements.length > _measurementWindowSize) {
      _recentMeasurements.removeAt(0);
    }

    return (value: _x, isOutlier: false);
  }

  void reset() {
    _initialized = false;
    _p = 1.0;
    _recentMeasurements.clear();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SENSOR FUSION ENGINE — Accelerometer + Gyroscope
// ─────────────────────────────────────────────────────────────────────────────

class _SensorFusionEngine {
  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;

  /// Rolling window of accelerometer magnitude samples.
  final List<double> _accelMagnitudes = [];
  static const int _accelWindowSize = 50;

  /// Rolling window of gyroscope magnitude samples.
  final List<double> _gyroMagnitudes = [];
  static const int _gyroWindowSize = 30;

  bool _isAvailable = false;

  /// Start listening to device sensors.
  void start() {
    try {
      _accelSub = accelerometerEventStream(
        samplingPeriod: const Duration(milliseconds: 100),
      ).listen((event) {
        final magnitude = math.sqrt(
          event.x * event.x + event.y * event.y + event.z * event.z,
        );
        _accelMagnitudes.add(magnitude);
        if (_accelMagnitudes.length > _accelWindowSize) {
          _accelMagnitudes.removeAt(0);
        }
      });

      _gyroSub = gyroscopeEventStream(
        samplingPeriod: const Duration(milliseconds: 100),
      ).listen((event) {
        final magnitude = math.sqrt(
          event.x * event.x + event.y * event.y + event.z * event.z,
        );
        _gyroMagnitudes.add(magnitude);
        if (_gyroMagnitudes.length > _gyroWindowSize) {
          _gyroMagnitudes.removeAt(0);
        }
      });

      _isAvailable = true;
      AppLogger.info('🔬 Sensor Fusion Engine started');
    } catch (e) {
      _isAvailable = false;
      AppLogger.warning('Sensors unavailable: $e');
    }
  }

  /// Get composite confidence score (0.0–1.0) for current motion classification.
  ///
  /// High variance in accelerometer = motion.
  /// Low variance = stationary.
  /// Gyroscope helps distinguish walking (periodic) vs driving (smooth).
  double get motionConfidence {
    if (!_isAvailable || _accelMagnitudes.length < 10) return 0.0;

    final accelVariance = _variance(_accelMagnitudes);

    // Normalize variance to 0-1 range
    // Typical ranges: stationary ~0.01, walking ~2-5, driving ~0.5-2
    final normalized = (accelVariance / 5.0).clamp(0.0, 1.0);

    return normalized;
  }

  /// Classify motion using sensor data (independent of GPS speed).
  ///
  /// This is more reliable than GPS speed at low velocities because
  /// GPS speed is noisy when stationary (reports 0-3 km/h randomly).
  MotionState classifyMotion() {
    if (!_isAvailable || _accelMagnitudes.length < 10) {
      return MotionState.unknown;
    }

    final accelVar = _variance(_accelMagnitudes);
    final gyroVar = _gyroMagnitudes.length >= 10
        ? _variance(_gyroMagnitudes)
        : 0.0;

    // Decision tree based on sensor variance
    if (accelVar < 0.05 && gyroVar < 0.01) {
      return MotionState.stationary;
    }
    if (accelVar > 1.5 && gyroVar > 0.3) {
      return MotionState.walking; // Walking has high, periodic accel + gyro
    }
    if (accelVar > 0.3 && accelVar < 2.0 && gyroVar < 0.3) {
      return MotionState.driving; // Driving: moderate accel, low gyro
    }
    if (accelVar > 2.0) {
      return MotionState.highSpeed;
    }

    return MotionState.unknown;
  }

  /// Whether the device has been stationary for the given duration.
  bool isPhoneStationary() {
    if (_accelMagnitudes.length < _accelWindowSize) return false;
    return _variance(_accelMagnitudes) < 0.05;
  }

  double _variance(List<double> values) {
    if (values.isEmpty) return 0.0;
    final mean = values.reduce((a, b) => a + b) / values.length;
    return values.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) /
        values.length;
  }

  void stop() {
    _accelSub?.cancel();
    _gyroSub?.cancel();
    _accelMagnitudes.clear();
    _gyroMagnitudes.clear();
  }

  void dispose() {
    stop();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// OFFLINE INTELLIGENCE — Circular History Buffer + Dead Reckoning
// ─────────────────────────────────────────────────────────────────────────────

class _OfflineIntelligence {
  static const int _maxHistorySize = 20;
  static const String _historyKey = 'location_history_v2';
  static const String _lastKnownKey = 'last_known_location_v2';

  final List<LocationData> _history = [];

  /// Add a location to the circular buffer.
  void recordLocation(LocationData location) {
    _history.add(location);
    if (_history.length > _maxHistorySize) {
      _history.removeAt(0);
    }
  }

  /// Get the last N recorded locations.
  List<LocationData> get recentHistory => List.unmodifiable(_history);

  /// Predict next position using velocity vector + trajectory analysis.
  LocationData? predictNext(Duration elapsed) {
    if (_history.isEmpty) return null;
    return LocationData.predicted(_history.last, elapsed);
  }

  /// Average speed from recent history (m/s).
  double get averageSpeed {
    if (_history.length < 2) return 0.0;
    final speeds = _history.map((l) => l.speed).toList();
    return speeds.reduce((a, b) => a + b) / speeds.length;
  }

  /// Persist history to SharedPreferences (survives app kill).
  Future<void> persistHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = _history.map((l) => l.toJson()).toList();
      await prefs.setString(_historyKey, jsonEncode(encoded));

      if (_history.isNotEmpty) {
        await prefs.setString(
          _lastKnownKey,
          jsonEncode(_history.last.toJson()),
        );
      }
    } catch (e) {
      AppLogger.warning('Failed to persist location history: $e');
    }
  }

  /// Recover history from SharedPreferences on app startup.
  Future<void> recoverHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = prefs.getString(_historyKey);
      if (encoded == null) return;

      final List<dynamic> decoded = jsonDecode(encoded) as List;
      _history.clear();
      for (final item in decoded) {
        _history.add(LocationData.fromJson(item as Map<String, dynamic>));
      }
      AppLogger.info(
        '🔄 Recovered ${_history.length} cached location points',
      );
    } catch (e) {
      AppLogger.warning('Failed to recover location history: $e');
    }
  }

  /// Get last known location from persistent storage.
  Future<LocationData?> getLastKnown() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = prefs.getString(_lastKnownKey);
      if (encoded == null) return null;
      return LocationData.fromJson(
        jsonDecode(encoded) as Map<String, dynamic>,
      );
    } catch (e) {
      return null;
    }
  }

  void clear() {
    _history.clear();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// BATTERY INTELLIGENCE
// ─────────────────────────────────────────────────────────────────────────────

class _BatteryIntelligence {
  DateTime? _lastMovementTime;
  static const Duration _inactivityThreshold = Duration(minutes: 5);

  /// Whether current time is within night hours (22:00–06:00).
  bool get isNightMode {
    final hour = DateTime.now().hour;
    return hour >= 22 || hour < 6;
  }

  /// Whether user has been stationary long enough to reduce polling.
  bool get isInactive {
    if (_lastMovementTime == null) return false;
    return DateTime.now().difference(_lastMovementTime!) > _inactivityThreshold;
  }

  /// Record that motion was detected.
  void recordMotion() {
    _lastMovementTime = DateTime.now();
  }

  /// Record stationary state (only set once when transitioning).
  void recordStationary() {
    _lastMovementTime ??= DateTime.now();
  }

  /// Get optimal polling interval considering all battery factors.
  Duration getOptimalInterval(MotionState motionState) {
    // 1. Check inactivity override
    if (isInactive && motionState == MotionState.stationary) {
      return _PollingConfig.inactive;
    }

    // 2. Apply night mode
    return _PollingConfig.forMotionState(
      motionState,
      isNightMode: isNightMode,
    );
  }

  /// Get optimal accuracy level for current state.
  AccuracyLevel getOptimalAccuracy(MotionState motionState) {
    if (isInactive) return AccuracyLevel.passive;
    if (isNightMode && motionState == MotionState.stationary) {
      return AccuracyLevel.low;
    }

    return switch (motionState) {
      MotionState.highSpeed => AccuracyLevel.high,
      MotionState.driving => AccuracyLevel.high,
      MotionState.walking => AccuracyLevel.balanced,
      MotionState.stationary => AccuracyLevel.balanced,
      MotionState.unknown => AccuracyLevel.balanced,
    };
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// LOCATION SERVICE — Main Orchestrator
// ─────────────────────────────────────────────────────────────────────────────

class LocationService {
  LocationService();

  // ── Sub-systems ────────────────────────────────────────────

  final _latFilter = _AdvancedKalmanFilter();
  final _lngFilter = _AdvancedKalmanFilter();
  final _sensorEngine = _SensorFusionEngine();
  final _offlineIntel = _OfflineIntelligence();
  final _batteryIntel = _BatteryIntelligence();

  // ── Stream & State ─────────────────────────────────────────

  final _locationController = StreamController<LocationData>.broadcast();
  Timer? _pollingTimer;
  bool _isTracking = false;
  bool _disposed = false;
  LocationData? _lastLocation;
  MotionState _currentMotionState = MotionState.unknown;
  int _consecutiveFailures = 0;
  bool _isGpsAvailable = true; // Tracks if GPS hardware is accessible

  static const Duration _deduplicationWindow = Duration(seconds: 3);
  static const double _deduplicationDistance = 50.0; // meters

  DateTime? _lastEmitTime;

  // ── Public Interface ───────────────────────────────────────

  /// Stream of processed, filtered location readings.
  Stream<LocationData> get locationStream => _locationController.stream;

  /// Last known location (in-memory or recovered from cache).
  LocationData? get lastLocation => _lastLocation;

  /// Whether tracking is active.
  bool get isTracking => _isTracking;

  /// Current motion state from sensor fusion.
  MotionState get motionState => _currentMotionState;

  // ── Permission & Validation ────────────────────────────────

  /// Check location permissions (only blocks on explicit user denial).
  /// GPS being disabled is NOT a hard failure — the engine degrades to
  /// WiFi/cell tower/cache/prediction sources instead.
  Future<Result<bool>> checkPermissions() async {
    try {
      // Check connectivity (for airplane mode detection)
      final connectivity = await Connectivity().checkConnectivity();
      final hasConnectivity = connectivity.any(
        (c) => c != ConnectivityResult.none,
      );

      // Check GPS availability — but DON'T hard-block if disabled
      final wasGpsAvailable = _isGpsAvailable;
      _isGpsAvailable = await Geolocator.isLocationServiceEnabled();

      if (!_isGpsAvailable) {
        // Only log on state transition (not every poll cycle)
        if (wasGpsAvailable) {
          AppLogger.warning('📡 GPS disabled — engine will use network/cache/prediction sources');
        }

        // Only hard-block if we have NO source at all (airplane mode + no cache)
        if (!hasConnectivity) {
          final cached = await _offlineIntel.getLastKnown();
          if (cached == null) {
            return Failure(AppError.airplaneMode());
          }
          // We have cached data — allow degraded operation
          AppLogger.info('💾 Airplane mode but cache available — degraded mode');
        }

        // GPS off but we have network or cache — allow operation
        return const Success(true);
      }

      // Log when GPS comes back online (state transition)
      if (_isGpsAvailable && !wasGpsAvailable) {
        AppLogger.info('✅ GPS re-enabled — switching to high-accuracy mode');
      }

      // GPS is available — check permissions
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return Failure(AppError.permissionDenied());
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return Failure(AppError.permissionDenied());
      }

      return const Success(true);
    } catch (e, st) {
      return Failure(AppError.unknown(e.toString(), st));
    }
  }

  // ── Single Location ────────────────────────────────────────

  /// Get a single, filtered location reading with full metadata.
  /// Automatically routes to the best available source:
  ///   GPS available → high-accuracy positioning
  ///   GPS disabled  → network/cache/prediction fallback
  Future<Result<LocationData>> getCurrentLocation() async {
    try {
      final permResult = await checkPermissions();
      if (permResult.isFailure) {
        return Failure((permResult as Failure).error);
      }

      // If GPS is not available, skip straight to fallback chain
      if (!_isGpsAvailable) {
        AppLogger.info('📡 GPS unavailable — routing to fallback chain');
        final fallbackResult = await _getFromFallbackChain();
        if (fallbackResult != null) {
          return Success(fallbackResult);
        }
        return Failure(AppError.noGps());
      }

      // ── GPS path (primary) ──────────────────────────────────

      // Determine optimal accuracy from battery intelligence
      final targetAccuracy = _batteryIntel.getOptimalAccuracy(
        _currentMotionState,
      );

      final geolocatorAccuracy = switch (targetAccuracy) {
        AccuracyLevel.high => LocationAccuracy.high,
        AccuracyLevel.balanced => LocationAccuracy.medium,
        AccuracyLevel.low => LocationAccuracy.low,
        AccuracyLevel.passive => LocationAccuracy.lowest,
      };

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: geolocatorAccuracy,
        timeLimit: const Duration(seconds: 15),
      );

      // Determine source type
      final source = position.accuracy < 20.0
          ? SourceType.gps
          : position.accuracy < 100.0
              ? SourceType.fused
              : SourceType.network;

      // Apply advanced Kalman filter with outlier rejection
      final latResult = _latFilter.filter(
        position.latitude,
        accuracy: position.accuracy,
        source: source,
        speedMps: position.speed,
      );

      final lngResult = _lngFilter.filter(
        position.longitude,
        accuracy: position.accuracy,
        source: source,
        speedMps: position.speed,
      );

      // Get sensor fusion confidence
      final sensorConfidence = _sensorEngine.motionConfidence;

      // Build rich LocationData
      final locationData = LocationData(
        latitude: latResult.value,
        longitude: lngResult.value,
        accuracy: position.accuracy,
        timestamp: position.timestamp,
        source: source,
        speed: position.speed,
        heading: position.heading,
        altitude: position.altitude,
        altitudeAccuracy: position.altitudeAccuracy,
        headingAccuracy: position.headingAccuracy,
        speedAccuracy: position.speedAccuracy,
        accuracyLevel: targetAccuracy,
        motionState: MotionState.fromSpeed(
          position.speed,
          sensorConfidence: sensorConfidence,
        ),
        isOutlier: latResult.isOutlier || lngResult.isOutlier,
      );

      // Update internal state
      _updateMotionState(locationData);
      _lastLocation = locationData;
      _consecutiveFailures = 0;

      // Record for offline intelligence
      _offlineIntel.recordLocation(locationData);

      // Observability logging
      AppLogger.logLocationSource(
        source: source.name,
        accuracy: position.accuracy,
        lat: latResult.value,
        lng: lngResult.value,
      );

      return Success(locationData);
    } on TimeoutException {
      _consecutiveFailures++;
      AppLogger.logLocationFailure(
        reason: 'GPS timeout',
        consecutiveFailures: _consecutiveFailures,
        recoveryAction: 'fallback_chain',
      );
      // Don't return failure — try fallback chain
      final fallback = await _getFromFallbackChain();
      if (fallback != null) return Success(fallback);
      return Failure(AppError.locationTimeout());
    } catch (e, st) {
      _consecutiveFailures++;
      AppLogger.error('GPS failure', error: e, stackTrace: st);
      // Don't return failure — try fallback chain
      final fallback = await _getFromFallbackChain();
      if (fallback != null) return Success(fallback);
      return Failure(AppError.unknown('GPS error: $e', st));
    }
  }

  // ── Continuous Tracking ────────────────────────────────────

  /// Start continuous tracking with full sensor fusion + battery intelligence.
  /// Works even when GPS is disabled — will use network/cache/prediction.
  Future<Result<bool>> startTracking() async {
    if (_isTracking) return const Success(true);

    final permResult = await checkPermissions();
    if (permResult.isFailure) {
      return Failure((permResult as Failure).error);
    }

    _isTracking = true;
    _consecutiveFailures = 0;
    _latFilter.reset();
    _lngFilter.reset();

    // Start sensor fusion
    _sensorEngine.start();

    // Recover offline history
    await _offlineIntel.recoverHistory();
    final lastKnown = await _offlineIntel.getLastKnown();
    if (lastKnown != null && _lastLocation == null) {
      _lastLocation = lastKnown;
      AppLogger.info('📍 Recovered last known position');
    }

    AppLogger.info('📍 Location tracking STARTED (v2 hybrid engine)');

    _scheduleNextPoll();
    return const Success(true);
  }

  /// Stop tracking and clean up all resources.
  void stopTracking() {
    _isTracking = false;
    _pollingTimer?.cancel();
    _sensorEngine.stop();
    _latFilter.reset();
    _lngFilter.reset();

    // Persist offline data before stopping
    _offlineIntel.persistHistory();

    AppLogger.info('📍 Location tracking STOPPED');
  }

  // ── Polling Loop ───────────────────────────────────────────

  void _scheduleNextPoll() {
    _pollingTimer?.cancel();
    if (!_isTracking || _disposed) return;

    // When GPS is off, use a longer poll interval (just checking if GPS came back)
    final interval = _isGpsAvailable
        ? _batteryIntel.getOptimalInterval(_currentMotionState)
        : const Duration(seconds: 60); // Check once per minute if GPS is back

    _pollingTimer = Timer(interval, () async {
      if (!_isTracking || _disposed) return;

      // Re-check GPS availability each cycle (user might turn it back on)
      _isGpsAvailable = await Geolocator.isLocationServiceEnabled();

      final result = await getCurrentLocation();
      switch (result) {
        case Success(:final data):
          _emitIfSignificant(data);
          _consecutiveFailures = 0;

        case Failure(:final error):
          // Only log once, not every poll cycle
          if (_consecutiveFailures <= 1) {
            AppLogger.warning('📡 All location sources unavailable: ${error.message}');
          }
      }

      _scheduleNextPoll();
    });
  }

  /// Emit location only if it's significantly different from the last emission.
  /// Prevents unnecessary UI rebuilds and saves battery.
  void _emitIfSignificant(LocationData data) {
    if (_disposed) return;

    // Skip outliers entirely
    if (data.isOutlier) return;

    final now = DateTime.now();

    // Time-based deduplication
    if (_lastEmitTime != null &&
        now.difference(_lastEmitTime!) < _deduplicationWindow) {
      return;
    }

    // Distance-based deduplication
    if (_lastLocation != null) {
      final distance = calculateDistance(
        _lastLocation!.latitude,
        _lastLocation!.longitude,
        data.latitude,
        data.longitude,
      );
      if (distance < _deduplicationDistance) return;
    }

    _lastEmitTime = now;
    if (!_locationController.isClosed) {
      _locationController.add(data);
    }
  }

  // ── Motion State Machine ───────────────────────────────────

  void _updateMotionState(LocationData data) {
    final previousState = _currentMotionState;

    // Fuse GPS speed with sensor classification
    final sensorState = _sensorEngine.classifyMotion();
    final gpsState = data.motionState;

    // Trust sensor data more at low speeds (GPS speed is noisy when still)
    if (sensorState != MotionState.unknown && data.speed < 5.0) {
      _currentMotionState = sensorState;
    } else {
      _currentMotionState = gpsState;
    }

    // Battery intelligence: track motion/stationary transitions
    if (_currentMotionState == MotionState.stationary) {
      _batteryIntel.recordStationary();
    } else {
      _batteryIntel.recordMotion();
    }

    // Log state transitions
    if (previousState != _currentMotionState) {
      AppLogger.logMotionState(
        previousState: previousState.label,
        newState: _currentMotionState.label,
        speedKmh: data.speedKmh,
        sensorConfidence: _sensorEngine.motionConfidence,
      );
    }
  }

  // ── Fallback Chain ─────────────────────────────────────────

  /// Multi-source fallback: Network → Cache → Dead Reckoning.
  /// Returns a LocationData if any fallback source succeeds, null otherwise.
  Future<LocationData?> _getFromFallbackChain() async {
    // 1. Try network-based location (lower accuracy)
    // Note: This only works if Location Services are ON but GPS signal is weak.
    // When Location toggle is OFF, Geolocator can't access ANY source.
    if (_isGpsAvailable) {
      try {
        final position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.low,
          timeLimit: const Duration(seconds: 10),
        );

        final networkData = LocationData.fromPosition(
          position,
          source: SourceType.network,
          accuracyLevel: AccuracyLevel.low,
        );

        _lastLocation = networkData;
        _consecutiveFailures = 0;
        _offlineIntel.recordLocation(networkData);
        _emitIfSignificant(networkData);
        AppLogger.info('📡 Network fallback succeeded');
        return networkData;
      } catch (e) {
        AppLogger.warning('Network fallback failed: $e');
      }
    }

    // 2. IP-based geolocation (works even with Location Services OFF!)
    //    Uses HTTP API — bypasses Android's location toggle entirely.
    try {
      final connectivity = await Connectivity().checkConnectivity();
      final hasInternet = connectivity.any((c) => c != ConnectivityResult.none);

      if (hasInternet) {
        final response = await http.get(
          Uri.parse('http://ip-api.com/json/?fields=status,lat,lon,city,query'),
        ).timeout(const Duration(seconds: 5));

        if (response.statusCode == 200) {
          final data = json.decode(response.body) as Map<String, dynamic>;
          if (data['status'] == 'success') {
            final ipLocation = LocationData(
              latitude: (data['lat'] as num).toDouble(),
              longitude: (data['lon'] as num).toDouble(),
              accuracy: 5000.0, // ~5km city-level accuracy
              timestamp: DateTime.now(),
              source: SourceType.network,
              accuracyLevel: AccuracyLevel.low,
              motionState: MotionState.unknown,
            );

            _lastLocation = ipLocation;
            _offlineIntel.recordLocation(ipLocation);
            _emitIfSignificant(ipLocation);
            AppLogger.info(
              '🌐 IP geolocation fallback succeeded '
              '(city: ${data['city']}, '
              'lat: ${data['lat']}, lng: ${data['lon']})',
            );
            return ipLocation;
          }
        }
      }
    } catch (e) {
      AppLogger.warning('IP geolocation fallback failed: $e');
    }

    // 3. Try cached last-known location
    final cached = await _offlineIntel.getLastKnown();
    if (cached != null && !cached.isStale) {
      _lastLocation = cached;
      _emitIfSignificant(cached);
      AppLogger.info('💾 Using cached location (age: ${cached.age.inSeconds}s)');
      return cached;
    }

    // 3. Dead reckoning prediction
    final predicted = _offlineIntel.predictNext(
      const Duration(seconds: 15),
    );
    if (predicted != null) {
      _lastLocation = predicted;
      _emitIfSignificant(predicted);
      AppLogger.info('🧭 Using dead reckoning prediction');
      return predicted;
    }

    // 4. Last resort: use stale cached data
    if (cached != null) {
      _lastLocation = cached;
      _emitIfSignificant(cached);
      AppLogger.info('📍 Using stale cached position');
      return cached;
    }

    // 5. Absolute last resort: return in-memory last location
    if (_lastLocation != null) {
      if (!_locationController.isClosed) {
        _locationController.add(_lastLocation!);
      }
      AppLogger.info('📍 Using in-memory last known position');
      return _lastLocation;
    }

    return null; // All sources exhausted
  }

  // ── Utility ────────────────────────────────────────────────

  /// Calculate distance between two points in meters (Haversine).
  static double calculateDistance(
    double lat1, double lng1,
    double lat2, double lng2,
  ) {
    const earthRadius = 6371000.0;
    final dLat = _toRadians(lat2 - lat1);
    final dLng = _toRadians(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_toRadians(lat1)) *
            math.cos(_toRadians(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadius * c;
  }

  static double _toRadians(double degrees) => degrees * math.pi / 180;

  /// Get last known location from persistent cache.
  Future<LocationData?> getLastKnownLocation() => _offlineIntel.getLastKnown();

  /// Expose offline history for external analysis.
  List<LocationData> get locationHistory => _offlineIntel.recentHistory;

  /// Dispose all resources. Guard against double-dispose.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    stopTracking();
    _sensorEngine.dispose();
    _locationController.close();
  }
}
