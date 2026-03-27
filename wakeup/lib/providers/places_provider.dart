/// PlacesProvider — Google Places API autocomplete and detail fetch.
/// Used by the destination search field on the home screen.
library;

import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:wakeup/config/api_config.dart';
import 'package:wakeup/core/app_logger.dart';
import 'package:wakeup/core/result.dart';
import 'package:wakeup/models/place.dart';
import 'package:wakeup/services/location_service.dart';

/// Provider for place search results.
final placeSearchProvider =
    StateNotifierProvider<PlaceSearchNotifier, List<PlaceSearchResult>>((ref) {
  return PlaceSearchNotifier();
});

class PlaceSearchNotifier extends StateNotifier<List<PlaceSearchResult>> {
  PlaceSearchNotifier() : super([]) {
    _locationFuture = _preloadLocation();
  }

  late Future<void> _locationFuture;

  Timer? _debounceTimer;
  double? _cachedLat;
  double? _cachedLng;

  Future<void> _preloadLocation() async {
    final locResult = await LocationService().getCurrentLocation();
    switch (locResult) {
      case Success(:final data):
        _cachedLat = data.latitude;
        _cachedLng = data.longitude;
      case Failure():
        break;
    }
  }

  /// Search places with debouncing (300ms).
  void search(String query) {
    _debounceTimer?.cancel();

    if (query.length < 2) {
      state = [];
      return;
    }

    _debounceTimer = Timer(const Duration(milliseconds: 50), () {
      _fetchPlaces(query);
    });
  }

  /// Force an immediate search and await completion.
  Future<void> searchImmediate(String query) async {
    _debounceTimer?.cancel();
    if (query.length < 2) {
      state = [];
      return;
    }
    await _fetchPlaces(query);
  }

  /// Clear search results.
  void clear() {
    _debounceTimer?.cancel();
    state = [];
  }

  /// Fetch place details (coordinates) by place ID.
  Future<PlaceDetail?> getPlaceDetail(String placeId) async {
    try {
      final url = ApiConfig.placesDetailUrl(placeId);
      final response = await http.get(Uri.parse(url)).timeout(
        const Duration(seconds: 10),
      );

      if (response.statusCode != 200) return null;

      final data = json.decode(response.body) as Map<String, dynamic>;
      if (data['status'] != 'OK') return null;

      return PlaceDetail.fromJson(data);
    } catch (e) {
      AppLogger.error('Place detail fetch failed', error: e);
      return null;
    }
  }

  Future<void> _fetchPlaces(String query) async {
    await _locationFuture; // Ensure we have location for distance_meters before searching
    try {
      if (!ApiConfig.isConfigured) {
        AppLogger.warning('Places API: key not configured');
        return;
      }

      final url = ApiConfig.placesAutocompleteUrl(
        Uri.encodeComponent(query),
        lat: _cachedLat,
        lng: _cachedLng,
      );
      final response = await http.get(Uri.parse(url)).timeout(
        const Duration(seconds: 5),
      );

      if (response.statusCode != 200) return;

      final data = json.decode(response.body) as Map<String, dynamic>;
      if (data['status'] != 'OK') return;

      final predictions = data['predictions'] as List;
      state = predictions
          .map((p) => PlaceSearchResult.fromJson(p as Map<String, dynamic>))
          .toList();
    } catch (e) {
      AppLogger.error('Places search failed', error: e);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }
}
