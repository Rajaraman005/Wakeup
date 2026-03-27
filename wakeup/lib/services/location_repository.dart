/// LocationRepository — Clean abstraction layer between LocationService and providers.
///
/// All location operations go through this single interface.
/// Returns Result<LocationData> everywhere — no raw exceptions leak to callers.
/// Handles permission flow, GPS validation, and source routing in one place.
library;

import 'dart:async';
import 'package:wakeup/core/result.dart';
import 'package:wakeup/models/location_data.dart';
import 'package:wakeup/services/location_service.dart';

// ─── Abstract Contract ──────────────────────────────────────────────────

/// Repository contract for dependency injection and testing.
abstract class LocationRepository {
  /// Get a single location reading.
  Future<Result<LocationData>> getCurrentLocation();

  /// Start continuous tracking.
  Future<Result<bool>> startTracking();

  /// Stop continuous tracking.
  void stopTracking();

  /// Stream of processed location updates.
  Stream<LocationData> get locationStream;

  /// Last known location (in-memory or cache-recovered).
  LocationData? get lastKnownLocation;

  /// Whether tracking is currently active.
  bool get isTracking;

  /// Current motion state.
  MotionState get currentMotionState;

  /// Get last known location from persistent cache.
  Future<LocationData?> getLastKnownFromCache();

  /// Recent location history buffer.
  List<LocationData> get locationHistory;

  /// Check if location services are available.
  Future<Result<bool>> checkAvailability();

  /// Clean up resources.
  void dispose();
}

// ─── Implementation ─────────────────────────────────────────────────────

/// Production implementation backed by LocationService.
class LocationRepositoryImpl implements LocationRepository {
  LocationRepositoryImpl({LocationService? service})
      : _service = service ?? LocationService();

  final LocationService _service;

  @override
  Future<Result<LocationData>> getCurrentLocation() =>
      _service.getCurrentLocation();

  @override
  Future<Result<bool>> startTracking() => _service.startTracking();

  @override
  void stopTracking() => _service.stopTracking();

  @override
  Stream<LocationData> get locationStream => _service.locationStream;

  @override
  LocationData? get lastKnownLocation => _service.lastLocation;

  @override
  bool get isTracking => _service.isTracking;

  @override
  MotionState get currentMotionState => _service.motionState;

  @override
  Future<LocationData?> getLastKnownFromCache() =>
      _service.getLastKnownLocation();

  @override
  List<LocationData> get locationHistory => _service.locationHistory;

  @override
  Future<Result<bool>> checkAvailability() => _service.checkPermissions();

  @override
  void dispose() => _service.dispose();
}
