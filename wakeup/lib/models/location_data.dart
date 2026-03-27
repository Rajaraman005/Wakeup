/// LocationData — Strongly-typed location model for the hybrid location engine.
///
/// Replaces raw `Position` usage throughout the app with rich metadata:
/// source tracking, accuracy classification, and motion state detection.
///
/// Architecture: Immutable value object with factory constructors for
/// seamless integration with `geolocator` and backward compatibility.
library;

import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

// ─── Enums ──────────────────────────────────────────────────────────────

/// Where this location reading originated from.
enum SourceType {
  /// High-accuracy satellite fix (GPS/GLONASS/Galileo).
  gps,

  /// Network-based approximation (WiFi/cell tower triangulation).
  network,

  /// Retrieved from persistent cache (SharedPreferences).
  cached,

  /// Platform fused provider (Android FusedLocationProvider combines GPS + Network).
  fused,

  /// Dead-reckoning prediction from velocity vector when signal is lost.
  predicted,
}

/// Requested accuracy level mapping to platform APIs.
enum AccuracyLevel {
  /// GPS satellite fix — ~3-10m accuracy, highest battery drain.
  high,

  /// Balanced — ~40m accuracy, moderate battery.
  balanced,

  /// Network only — ~100-500m accuracy, low battery.
  low,

  /// Passive — piggybacks on other apps' location requests, zero extra drain.
  passive,
}

/// Motion classification derived from speed + sensor fusion.
enum MotionState {
  /// < 0.5 m/s — device at rest.
  stationary,

  /// 0.5–2.5 m/s — human walking pace.
  walking,

  /// 2.5–30 m/s (~9–108 km/h) — vehicle in traffic/city.
  driving,

  /// > 30 m/s (~108 km/h) — highway / train.
  highSpeed,

  /// Cannot determine (no speed data).
  unknown;

  /// Classify motion from speed (m/s) and optional sensor confidence.
  factory MotionState.fromSpeed(double speedMps, {double? sensorConfidence}) {
    // If sensor fusion provides high confidence, trust it
    if (sensorConfidence != null && sensorConfidence > 0.8) {
      // Sensor data is more reliable at low speeds
      if (speedMps < 0.5) return MotionState.stationary;
      if (speedMps < 2.5) return MotionState.walking;
    }

    if (speedMps < 0) return MotionState.unknown;
    if (speedMps < 0.5) return MotionState.stationary;
    if (speedMps < 2.5) return MotionState.walking;
    if (speedMps < 30.0) return MotionState.driving;
    return MotionState.highSpeed;
  }

  /// Human-readable label.
  String get label => switch (this) {
        MotionState.stationary => 'Stationary',
        MotionState.walking => 'Walking',
        MotionState.driving => 'Driving',
        MotionState.highSpeed => 'High Speed',
        MotionState.unknown => 'Unknown',
      };
}

// ─── LocationData Model ─────────────────────────────────────────────────

/// Immutable location reading with rich metadata.
class LocationData {
  const LocationData({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.timestamp,
    required this.source,
    this.speed = 0.0,
    this.heading = 0.0,
    this.altitude = 0.0,
    this.altitudeAccuracy = 0.0,
    this.headingAccuracy = 0.0,
    this.speedAccuracy = 0.0,
    this.accuracyLevel = AccuracyLevel.high,
    this.motionState = MotionState.unknown,
    this.satelliteCount,
    this.isOutlier = false,
  });

  // ── Core fields ────────────────────────────────────────────

  final double latitude;
  final double longitude;

  /// Horizontal accuracy in meters. Lower = better.
  final double accuracy;

  /// When this reading was taken.
  final DateTime timestamp;

  /// Where this reading came from (GPS, network, cache, prediction).
  final SourceType source;

  // ── Extended fields ────────────────────────────────────────

  /// Speed in meters per second.
  final double speed;

  /// Heading in degrees (0-360, north = 0).
  final double heading;

  /// Altitude in meters above sea level.
  final double altitude;

  /// Vertical accuracy in meters.
  final double altitudeAccuracy;

  /// Heading accuracy in degrees.
  final double headingAccuracy;

  /// Speed accuracy in m/s.
  final double speedAccuracy;

  // ── Classification fields ──────────────────────────────────

  /// What accuracy level was requested for this reading.
  final AccuracyLevel accuracyLevel;

  /// Computed motion state from speed + sensor fusion.
  final MotionState motionState;

  /// Number of satellites used (GPS only, null for network).
  final int? satelliteCount;

  /// Whether the Kalman filter flagged this as an outlier.
  final bool isOutlier;

  // ── Computed Properties ────────────────────────────────────

  /// Speed in km/h.
  double get speedKmh => speed * 3.6;

  /// Whether this is a high-quality reading (< 20m accuracy from GPS).
  bool get isHighQuality => accuracy < 20.0 && source == SourceType.gps;

  /// Whether this reading is from a live source (not cached/predicted).
  bool get isLive =>
      source == SourceType.gps ||
      source == SourceType.network ||
      source == SourceType.fused;

  /// Age of this reading.
  Duration get age => DateTime.now().difference(timestamp);

  /// Whether this reading is stale (> 2 minutes old).
  bool get isStale => age > const Duration(minutes: 2);

  // ── Factory Constructors ───────────────────────────────────

  /// Create from `geolocator` Position with source metadata.
  factory LocationData.fromPosition(
    Position position, {
    SourceType source = SourceType.gps,
    AccuracyLevel accuracyLevel = AccuracyLevel.high,
    double? sensorConfidence,
  }) {
    return LocationData(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
      timestamp: position.timestamp,
      source: source,
      speed: position.speed,
      heading: position.heading,
      altitude: position.altitude,
      altitudeAccuracy: position.altitudeAccuracy,
      headingAccuracy: position.headingAccuracy,
      speedAccuracy: position.speedAccuracy,
      accuracyLevel: accuracyLevel,
      motionState: MotionState.fromSpeed(
        position.speed,
        sensorConfidence: sensorConfidence,
      ),
    );
  }

  /// Create from cached JSON (SharedPreferences recovery).
  factory LocationData.fromJson(Map<String, dynamic> json) {
    return LocationData(
      latitude: (json['lat'] as num).toDouble(),
      longitude: (json['lng'] as num).toDouble(),
      accuracy: (json['acc'] as num? ?? 0).toDouble(),
      timestamp: DateTime.fromMillisecondsSinceEpoch(json['ts'] as int),
      source: SourceType.cached,
      speed: (json['spd'] as num? ?? 0).toDouble(),
      heading: (json['hdg'] as num? ?? 0).toDouble(),
      altitude: (json['alt'] as num? ?? 0).toDouble(),
      motionState: MotionState.values[json['mot'] as int? ?? 4],
    );
  }

  /// Predict next position using velocity vector (dead reckoning).
  /// Used when GPS signal is lost to maintain continuity.
  factory LocationData.predicted(LocationData last, Duration elapsed) {
    if (last.speed < 0.5) {
      // Stationary — predict same position
      return last.copyWith(
        source: SourceType.predicted,
        timestamp: DateTime.now(),
      );
    }

    // Dead reckoning: project forward using heading + speed
    final seconds = elapsed.inMilliseconds / 1000.0;
    final distanceMeters = last.speed * seconds;

    // Approximate lat/lng offset (good enough for < 60s predictions)
    const metersPerDegreeLat = 111320.0;
    final metersPerDegreeLng =
        111320.0 * _cos(last.latitude * 3.14159265 / 180.0);

    final headingRad = last.heading * 3.14159265 / 180.0;
    final dLat = (distanceMeters * _cos(headingRad)) / metersPerDegreeLat;
    final dLng = (distanceMeters * _sin(headingRad)) / metersPerDegreeLng;

    return LocationData(
      latitude: last.latitude + dLat,
      longitude: last.longitude + dLng,
      accuracy: last.accuracy + (distanceMeters * 0.1), // Uncertainty grows
      timestamp: DateTime.now(),
      source: SourceType.predicted,
      speed: last.speed,
      heading: last.heading,
      altitude: last.altitude,
      accuracyLevel: AccuracyLevel.low,
      motionState: last.motionState,
    );
  }

  // ── Serialization ──────────────────────────────────────────

  /// Compact JSON for SharedPreferences storage.
  Map<String, dynamic> toJson() => {
        'lat': latitude,
        'lng': longitude,
        'acc': accuracy,
        'ts': timestamp.millisecondsSinceEpoch,
        'spd': speed,
        'hdg': heading,
        'alt': altitude,
        'mot': motionState.index,
      };

  // ── Conversion Helpers ─────────────────────────────────────

  /// Convert back to `geolocator` Position for backward compatibility.
  Position toPosition() => Position(
        latitude: latitude,
        longitude: longitude,
        timestamp: timestamp,
        accuracy: accuracy,
        altitude: altitude,
        altitudeAccuracy: altitudeAccuracy,
        heading: heading,
        headingAccuracy: headingAccuracy,
        speed: speed,
        speedAccuracy: speedAccuracy,
      );

  /// Convert to Google Maps LatLng.
  LatLng toLatLng() => LatLng(latitude, longitude);

  // ── CopyWith ───────────────────────────────────────────────

  LocationData copyWith({
    double? latitude,
    double? longitude,
    double? accuracy,
    DateTime? timestamp,
    SourceType? source,
    double? speed,
    double? heading,
    double? altitude,
    double? altitudeAccuracy,
    double? headingAccuracy,
    double? speedAccuracy,
    AccuracyLevel? accuracyLevel,
    MotionState? motionState,
    int? satelliteCount,
    bool? isOutlier,
  }) {
    return LocationData(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      accuracy: accuracy ?? this.accuracy,
      timestamp: timestamp ?? this.timestamp,
      source: source ?? this.source,
      speed: speed ?? this.speed,
      heading: heading ?? this.heading,
      altitude: altitude ?? this.altitude,
      altitudeAccuracy: altitudeAccuracy ?? this.altitudeAccuracy,
      headingAccuracy: headingAccuracy ?? this.headingAccuracy,
      speedAccuracy: speedAccuracy ?? this.speedAccuracy,
      accuracyLevel: accuracyLevel ?? this.accuracyLevel,
      motionState: motionState ?? this.motionState,
      satelliteCount: satelliteCount ?? this.satelliteCount,
      isOutlier: isOutlier ?? this.isOutlier,
    );
  }

  @override
  String toString() =>
      'LocationData($latitude, $longitude | '
      'accuracy: ${accuracy.toStringAsFixed(1)}m | '
      'speed: ${speedKmh.toStringAsFixed(1)}km/h | '
      'source: ${source.name} | '
      'motion: ${motionState.label})';
}

// ── Private math helpers (avoid importing dart:math in model) ──────────

double _cos(double x) {
  // Taylor series approximation (sufficient for our use)
  final x2 = x * x;
  return 1 - x2 / 2 + x2 * x2 / 24;
}

double _sin(double x) {
  final x2 = x * x;
  return x - x2 * x / 6 + x2 * x2 * x / 120;
}
