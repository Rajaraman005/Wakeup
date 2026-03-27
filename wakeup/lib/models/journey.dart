/// Journey model — the core state of the app.
/// Immutable with copyWith for Riverpod state updates.
library;

import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:wakeup/models/nearby_stop.dart';

/// Represents the current phase of a journey.
enum JourneyStatus {
  /// No active journey. Default state.
  idle,

  /// User has set destination, journey is being prepared.
  preparing,

  /// Actively tracking location and calculating ETA.
  tracking,

  /// ETA is approaching the buffer threshold.
  approaching,

  /// Alarm has been triggered — WAKE UP!
  alarming,

  /// User has arrived at destination.
  arrived,

  /// Journey was cancelled by user.
  cancelled,
}

/// Core journey data model.
class Journey {
  const Journey({
    this.origin,
    required this.destination,
    required this.destinationName,
    required this.destinationAddress,
    required this.bufferMinutes,
    this.currentPosition,
    this.etaSeconds,
    this.distanceMeters,
    this.currentSpeedMps,
    this.status = JourneyStatus.idle,
    this.routePoints = const [],
    this.routePolyline,
    this.startTime,
    this.isOfflineMode = false,
    this.lastError,
    this.intermediateStops = const [],
  });

  /// User's starting position (auto-detected).
  final LatLng? origin;

  /// Target destination coordinates.
  final LatLng destination;

  /// Display name of destination.
  final String destinationName;

  /// Full address of destination.
  final String destinationAddress;

  /// User-selected buffer time in minutes.
  final int bufferMinutes;

  /// Current GPS position.
  final LatLng? currentPosition;

  /// Estimated time of arrival in seconds.
  final int? etaSeconds;

  /// Remaining distance in meters.
  final double? distanceMeters;

  /// Current speed in meters per second.
  final double? currentSpeedMps;

  /// Current journey status.
  final JourneyStatus status;

  /// Decoded route polyline points for map display.
  final List<LatLng> routePoints;

  /// Encoded polyline string from Directions API.
  final String? routePolyline;

  /// When the journey tracking started.
  final DateTime? startTime;

  /// Whether we're operating in offline/cached mode.
  final bool isOfflineMode;

  /// Last error encountered (for UI display).
  final String? lastError;

  /// Selected intermediate checkpoint stops.
  final List<NearbyStop> intermediateStops;

  /// Whether the alarm should trigger.
  bool get shouldTriggerAlarm =>
      etaSeconds != null && etaSeconds! <= (bufferMinutes * 60);

  /// Human-readable ETA string.
  String get etaDisplay {
    if (etaSeconds == null) return '--';
    final minutes = etaSeconds! ~/ 60;
    if (minutes < 1) return 'Less than 1 min';
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final remainingMins = minutes % 60;
    return '${hours}h ${remainingMins}m';
  }

  /// Human-readable distance string.
  String get distanceDisplay {
    if (distanceMeters == null) return '--';
    if (distanceMeters! < 1000) {
      return '${distanceMeters!.toStringAsFixed(0)} m';
    }
    return '${(distanceMeters! / 1000).toStringAsFixed(1)} km';
  }

  /// Current speed in km/h.
  double get speedKmh => (currentSpeedMps ?? 0) * 3.6;

  /// Time until alarm in minutes (null if no ETA).
  int? get minutesUntilAlarm {
    if (etaSeconds == null) return null;
    final remaining = (etaSeconds! / 60).ceil() - bufferMinutes;
    return remaining > 0 ? remaining : 0;
  }

  /// Creates a copy with updated fields.
  Journey copyWith({
    LatLng? origin,
    LatLng? destination,
    String? destinationName,
    String? destinationAddress,
    int? bufferMinutes,
    LatLng? currentPosition,
    int? etaSeconds,
    double? distanceMeters,
    double? currentSpeedMps,
    JourneyStatus? status,
    List<LatLng>? routePoints,
    String? routePolyline,
    DateTime? startTime,
    bool? isOfflineMode,
    String? lastError,
    List<NearbyStop>? intermediateStops,
  }) {
    return Journey(
      origin: origin ?? this.origin,
      destination: destination ?? this.destination,
      destinationName: destinationName ?? this.destinationName,
      destinationAddress: destinationAddress ?? this.destinationAddress,
      bufferMinutes: bufferMinutes ?? this.bufferMinutes,
      currentPosition: currentPosition ?? this.currentPosition,
      etaSeconds: etaSeconds ?? this.etaSeconds,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      currentSpeedMps: currentSpeedMps ?? this.currentSpeedMps,
      status: status ?? this.status,
      routePoints: routePoints ?? this.routePoints,
      routePolyline: routePolyline ?? this.routePolyline,
      startTime: startTime ?? this.startTime,
      isOfflineMode: isOfflineMode ?? this.isOfflineMode,
      lastError: lastError ?? this.lastError,
      intermediateStops: intermediateStops ?? this.intermediateStops,
    );
  }
}
