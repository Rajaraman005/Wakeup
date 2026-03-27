/// RouteService — ETA calculation, route polyline, deviation detection,
/// and offline fallback using Google Directions API.
library;

import 'dart:async';
import 'dart:convert';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakeup/config/api_config.dart';
import 'package:wakeup/core/analytics_service.dart';
import 'package:wakeup/core/app_error.dart';
import 'package:wakeup/core/app_logger.dart';
import 'package:wakeup/core/result.dart';
import 'package:wakeup/core/retry.dart';
import 'package:wakeup/services/location_service.dart';

/// Route data returned from Directions API.
class RouteData {
  const RouteData({
    required this.etaSeconds,
    required this.distanceMeters,
    required this.polyline,
    required this.polylinePoints,
    this.summary,
  });

  final int etaSeconds;
  final double distanceMeters;
  final String polyline;
  final List<LatLng> polylinePoints;
  final String? summary;
}

class RouteService {
  RouteService();

  /// Cached route data for offline fallback.
  RouteData? _cachedRoute;
  String? _cachedRouteKey;

  /// Deviation threshold in meters.
  static const double _deviationThreshold = 500.0;

  /// Get route with ETA (traffic-aware) from Google Directions API.
  /// Uses retry with exponential backoff on failure.
  Future<Result<RouteData>> getRoute({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
  }) async {
    if (!ApiConfig.isConfigured) {
      return Failure(AppError.apiFailure('API key not configured'));
    }

    try {
      final routeData = await retryWithBackoff(
        () => _fetchRoute(originLat, originLng, destLat, destLng),
        maxRetries: 3,
        operationName: 'getRoute',
      );

      // Cache for offline fallback
      _cachedRoute = routeData;
      _cachedRouteKey = '${originLat.toStringAsFixed(3)},${originLng.toStringAsFixed(3)}'
          '->${destLat.toStringAsFixed(3)},${destLng.toStringAsFixed(3)}';
      await _persistRoute(routeData);

      return Success(routeData);
    } catch (e, st) {
      AppLogger.error('Route fetch failed, trying cache', error: e, stackTrace: st);
      await AnalyticsService.logEtaError(reason: e.toString());

      // Try offline fallback
      final cached = await _getCachedRoute(destLat, destLng);
      if (cached != null) {
        AppLogger.info('📦 Using cached route (offline fallback)');
        return Success(cached);
      }

      return Failure(AppError.apiFailure(e.toString()));
    }
  }

  /// Get only the ETA (faster, for periodic updates).
  Future<Result<int>> getETA({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
    double? currentSpeedMps,
  }) async {
    final routeResult = await getRoute(
      originLat: originLat,
      originLng: originLng,
      destLat: destLat,
      destLng: destLng,
    );

    return routeResult.map((route) => route.etaSeconds);
  }

  /// Estimate ETA offline using distance and current speed.
  /// Used when API is unavailable and no cache exists.
  int estimateETAOffline({
    required double distanceMeters,
    required double currentSpeedMps,
  }) {
    if (currentSpeedMps <= 0) {
      // Assume average city driving speed: 30 km/h
      return (distanceMeters / 8.33).round(); // 30 km/h = 8.33 m/s
    }
    return (distanceMeters / currentSpeedMps).round();
  }

  /// Check if user has deviated from the route.
  /// Returns the deviation distance in meters, or null if on route.
  double? checkDeviation({
    required LatLng currentPosition,
    required List<LatLng> routePoints,
  }) {
    if (routePoints.isEmpty) return null;

    double minDistance = double.infinity;
    for (final point in routePoints) {
      final dist = LocationService.calculateDistance(
        currentPosition.latitude,
        currentPosition.longitude,
        point.latitude,
        point.longitude,
      );
      if (dist < minDistance) minDistance = dist;
    }

    if (minDistance > _deviationThreshold) {
      AppLogger.warning(
        '⚠️ Route deviation detected: ${minDistance.toStringAsFixed(0)}m',
      );
      AnalyticsService.logRouteDeviation(deviationMeters: minDistance);
      return minDistance;
    }

    return null;
  }

  /// Internal: Fetch route from Google Directions API.
  Future<RouteData> _fetchRoute(
    double originLat,
    double originLng,
    double destLat,
    double destLng,
  ) async {
    final url = ApiConfig.directionsUrl(
      originLat: originLat,
      originLng: originLng,
      destLat: destLat,
      destLng: destLng,
    );

    final response = await http.get(Uri.parse(url)).timeout(
      const Duration(seconds: 10),
    );

    if (response.statusCode != 200) {
      throw Exception('Directions API returned ${response.statusCode}');
    }

    final data = json.decode(response.body) as Map<String, dynamic>;
    final status = data['status'] as String;

    if (status != 'OK') {
      if (status == 'ZERO_RESULTS') {
        throw Exception('No route found');
      }
      throw Exception('Directions API error: $status');
    }

    final routes = data['routes'] as List;
    if (routes.isEmpty) {
      throw Exception('No routes in response');
    }

    final route = routes[0] as Map<String, dynamic>;
    final legs = route['legs'] as List;
    final leg = legs[0] as Map<String, dynamic>;

    // Use traffic-aware duration if available, else standard
    final durationData = (leg['duration_in_traffic'] ?? leg['duration'])
        as Map<String, dynamic>;
    final distanceData = leg['distance'] as Map<String, dynamic>;

    // Decode polyline
    final overviewPolyline = route['overview_polyline'] as Map<String, dynamic>;
    final encodedPolyline = overviewPolyline['points'] as String;
    final points = _decodePolyline(encodedPolyline);

    final etaSeconds = durationData['value'] as int;

    AppLogger.logEta(
      etaSeconds: etaSeconds,
      bufferSeconds: 0, // Will be checked by provider
      distanceKm: (distanceData['value'] as int) / 1000.0,
    );

    return RouteData(
      etaSeconds: etaSeconds,
      distanceMeters: (distanceData['value'] as int).toDouble(),
      polyline: encodedPolyline,
      polylinePoints: points,
      summary: route['summary'] as String?,
    );
  }

  /// Decode Google encoded polyline into LatLng points.
  List<LatLng> _decodePolyline(String encoded) {
    final points = <LatLng>[];
    int index = 0;
    int lat = 0;
    int lng = 0;

    while (index < encoded.length) {
      // Decode latitude
      int shift = 0;
      int result = 0;
      int b;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1F) << shift;
        shift += 5;
      } while (b >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      // Decode longitude
      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1F) << shift;
        shift += 5;
      } while (b >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      points.add(LatLng(lat / 1E5, lng / 1E5));
    }

    return points;
  }

  /// Persist route to shared preferences for offline access.
  Future<void> _persistRoute(RouteData route) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = json.encode({
        'eta': route.etaSeconds,
        'distance': route.distanceMeters,
        'polyline': route.polyline,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
      await prefs.setString('cached_route', data);
      await prefs.setString('cached_route_key', _cachedRouteKey ?? '');
    } catch (e) {
      AppLogger.warning('Failed to cache route: $e');
    }
  }

  /// Get cached route from shared preferences.
  Future<RouteData?> _getCachedRoute(double destLat, double destLng) async {
    try {
      if (_cachedRoute != null) return _cachedRoute;

      final prefs = await SharedPreferences.getInstance();
      final dataStr = prefs.getString('cached_route');
      if (dataStr == null) return null;

      final data = json.decode(dataStr) as Map<String, dynamic>;
      final timestamp = data['timestamp'] as int;

      // Only use cache if less than 1 hour old
      final age = DateTime.now().millisecondsSinceEpoch - timestamp;
      if (age > 3600000) return null;

      final polyline = data['polyline'] as String;
      return RouteData(
        etaSeconds: data['eta'] as int,
        distanceMeters: (data['distance'] as num).toDouble(),
        polyline: polyline,
        polylinePoints: _decodePolyline(polyline),
      );
    } catch (e) {
      AppLogger.warning('Failed to read cached route: $e');
      return null;
    }
  }
}
