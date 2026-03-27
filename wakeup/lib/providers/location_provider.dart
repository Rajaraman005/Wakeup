/// LocationProvider — Riverpod state management for the hybrid location engine.
///
/// Exposes LocationState to the UI with automatic low-power mode switching,
/// deduplication of rebuilds, and clean error propagation.
library;

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakeup/core/result.dart';
import 'package:wakeup/models/location_data.dart';
import 'package:wakeup/services/location_repository.dart';

// ─── State ──────────────────────────────────────────────────────────────

/// Immutable location state exposed to the UI.
class LocationState {
  const LocationState({
    this.currentLocation,
    this.motionState = MotionState.unknown,
    this.source = SourceType.gps,
    this.accuracyLevel = AccuracyLevel.high,
    this.isTracking = false,
    this.error,
    this.lastUpdated,
  });

  /// Current location reading (null if never obtained).
  final LocationData? currentLocation;

  /// Motion classification from sensor fusion.
  final MotionState motionState;

  /// Which source provided the latest reading.
  final SourceType source;

  /// Current accuracy level the engine is targeting.
  final AccuracyLevel accuracyLevel;

  /// Whether continuous tracking is active.
  final bool isTracking;

  /// Last error (null if healthy).
  final String? error;

  /// Timestamp of last successful update.
  final DateTime? lastUpdated;

  // ── Computed ──

  /// Whether we have a valid location.
  bool get hasLocation => currentLocation != null;

  /// Whether the last reading is stale (> 2 min).
  bool get isStale => currentLocation?.isStale ?? true;

  /// Human-readable accuracy string.
  String get accuracyDisplay =>
      currentLocation != null
          ? '${currentLocation!.accuracy.toStringAsFixed(0)}m'
          : '--';

  /// Human-readable speed string.
  String get speedDisplay =>
      currentLocation != null
          ? '${currentLocation!.speedKmh.toStringAsFixed(1)} km/h'
          : '--';

  LocationState copyWith({
    LocationData? currentLocation,
    MotionState? motionState,
    SourceType? source,
    AccuracyLevel? accuracyLevel,
    bool? isTracking,
    String? error,
    DateTime? lastUpdated,
  }) {
    return LocationState(
      currentLocation: currentLocation ?? this.currentLocation,
      motionState: motionState ?? this.motionState,
      source: source ?? this.source,
      accuracyLevel: accuracyLevel ?? this.accuracyLevel,
      isTracking: isTracking ?? this.isTracking,
      error: error,
      lastUpdated: lastUpdated ?? this.lastUpdated,
    );
  }
}

// ─── Provider ───────────────────────────────────────────────────────────

/// Global location provider.
final locationProvider =
    StateNotifierProvider<LocationNotifier, LocationState>((ref) {
  return LocationNotifier();
});

class LocationNotifier extends StateNotifier<LocationState> {
  LocationNotifier() : super(const LocationState());

  final LocationRepository _repository = LocationRepositoryImpl();
  StreamSubscription<LocationData>? _streamSub;

  /// Start continuous location tracking.
  Future<void> startTracking() async {
    final result = await _repository.startTracking();

    switch (result) {
      case Success():
        state = state.copyWith(isTracking: true, error: null);

        // Subscribe to filtered location stream
        _streamSub = _repository.locationStream.listen(
          _onLocationUpdate,
          onError: (e) {
            state = state.copyWith(error: e.toString());
          },
        );

      case Failure(:final error):
        state = state.copyWith(
          isTracking: false,
          error: error.message,
        );
    }
  }

  /// Stop tracking.
  void stopTracking() {
    _streamSub?.cancel();
    _repository.stopTracking();
    state = state.copyWith(isTracking: false);
  }

  /// Get a single location reading (on-demand).
  Future<LocationData?> getCurrentLocation() async {
    final result = await _repository.getCurrentLocation();
    switch (result) {
      case Success(:final data):
        _onLocationUpdate(data);
        return data;
      case Failure(:final error):
        state = state.copyWith(error: error.message);
        return null;
    }
  }

  /// Handle incoming location updates from the stream.
  void _onLocationUpdate(LocationData data) {
    if (!mounted) return;

    state = state.copyWith(
      currentLocation: data,
      motionState: data.motionState,
      source: data.source,
      accuracyLevel: data.accuracyLevel,
      error: null,
      lastUpdated: DateTime.now(),
    );
  }

  /// Check if location services are available without starting tracking.
  Future<bool> checkAvailability() async {
    final result = await _repository.checkAvailability();
    if (result.isFailure) {
      state = state.copyWith(
        error: (result as Failure).error.message,
      );
      return false;
    }
    return true;
  }

  @override
  void dispose() {
    _streamSub?.cancel();
    _repository.dispose();
    super.dispose();
  }
}
