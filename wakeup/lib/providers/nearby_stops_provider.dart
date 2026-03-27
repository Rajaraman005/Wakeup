/// NearbyStopsProvider — Riverpod state management for nearby stops.
/// Wraps NearbyStopsService and exposes selection state to UI.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakeup/models/nearby_stop.dart';
import 'package:wakeup/services/nearby_stops_service.dart';

/// Global provider for nearby stops state.
final nearbyStopsProvider =
    StateNotifierProvider<NearbyStopsNotifier, NearbyStopsState>((ref) {
  return NearbyStopsNotifier();
});

/// Encapsulates loading, error, and data state.
class NearbyStopsState {
  const NearbyStopsState({
    this.stops = const [],
    this.isLoading = false,
    this.error,
    this.radiusKm = 5,
  });

  final List<NearbyStop> stops;
  final bool isLoading;
  final String? error;
  final int radiusKm;

  /// Selected stops only.
  List<NearbyStop> get selected => stops.where((s) => s.isSelected).toList();

  NearbyStopsState copyWith({
    List<NearbyStop>? stops,
    bool? isLoading,
    String? error,
    int? radiusKm,
  }) {
    return NearbyStopsState(
      stops: stops ?? this.stops,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      radiusKm: radiusKm ?? this.radiusKm,
    );
  }
}

class NearbyStopsNotifier extends StateNotifier<NearbyStopsState> {
  NearbyStopsNotifier() : super(const NearbyStopsState());

  final _service = NearbyStopsService();

  /// Fetch stops within radius of destination coordinates.
  Future<void> fetchStops({
    required double lat,
    required double lng,
    required int radiusKm,
  }) async {
    state = state.copyWith(isLoading: true, error: null, radiusKm: radiusKm);

    try {
      final stops = await _service.fetchNearbyStops(
        lat: lat,
        lng: lng,
        radiusKm: radiusKm,
      );

      if (!mounted) return;

      if (stops.isEmpty) {
        state = state.copyWith(
          stops: [],
          isLoading: false,
          error: 'No stops found within ${radiusKm}km. Try increasing radius.',
        );
      } else {
        state = state.copyWith(stops: stops, isLoading: false, error: null);
      }
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Toggle selection of a specific stop.
  void toggleSelection(String stopId) {
    final updated = state.stops.map((stop) {
      if (stop.id == stopId) {
        return stop.copyWith(isSelected: !stop.isSelected);
      }
      return stop;
    }).toList();

    state = state.copyWith(stops: updated);
  }

  /// Mark a stop as reached (called during tracking).
  void markReached(String stopId) {
    final updated = state.stops.map((stop) {
      if (stop.id == stopId) {
        return stop.copyWith(isReached: true);
      }
      return stop;
    }).toList();

    state = state.copyWith(stops: updated);
  }

  /// Reset all stops to not reached (for simulation/restart).
  void resetReached() {
    final updated =
        state.stops.map((stop) => stop.copyWith(isReached: false)).toList();
    state = state.copyWith(stops: updated);
  }
  void setRadius(int km) {
    state = state.copyWith(radiusKm: km);
  }

  /// Clear all state.
  void clear() {
    state = const NearbyStopsState();
  }
}
