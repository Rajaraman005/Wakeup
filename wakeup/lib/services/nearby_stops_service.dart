/// NearbyStopsService — FAANG-level Route-Corridor POI Discovery.
///
/// Architecture:
///   1. Get user's current GPS position
///   2. Fetch driving route from user → destination via OSRM (free)
///   3. Sample N waypoints along the route polyline
///   4. Query Overpass API for POIs within a corridor around those waypoints
///   5. Filter: only return POIs within `corridorWidth` meters of the route
///
///   L1: In-memory cache (session lifetime)
///   L2: SharedPreferences persistent cache (24h TTL)
///   L3: OSRM + Overpass API (live)
///
/// Features: retry w/ exponential backoff, request deduplication,
/// geo-hash cache keys, fallback chain, timeout protection.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakeup/core/app_logger.dart';
import 'package:wakeup/models/nearby_stop.dart';

class NearbyStopsService {
  NearbyStopsService._();
  factory NearbyStopsService() => _instance;

  static final NearbyStopsService _instance = NearbyStopsService._();

  // ─── Configuration ─────────────────────────────────────────────
  static const int _maxResults = 15;
  static const int _maxRetries = 3;
  static const Duration _requestTimeout = Duration(seconds: 12);
  static const Duration _cacheTTL = Duration(hours: 24);
  static const String _cachePrefix = 'nearby_stops_';

  /// How close (in meters) a POI must be to the route to be included.
  static const double _defaultCorridorWidth = 1000.0; // 1km corridor

  // ─── L1: In-memory cache ───────────────────────────────────────
  final Map<String, _CacheEntry> _memoryCache = {};

  // ─── Request deduplication ─────────────────────────────────────
  final Map<String, Future<List<NearbyStop>>> _inflightRequests = {};

  /// Generate a geo-hash cache key rounded to ~1.1km precision.
  String _cacheKey(double lat, double lng, int radiusKm) {
    final rLat = (lat * 100).round() / 100;
    final rLng = (lng * 100).round() / 100;
    return '$_cachePrefix${rLat}_${rLng}_${radiusKm}km';
  }

  // ─── ROUTE-AWARE DISCOVERY ─────────────────────────────────────

  /// Fetch the driving route from OSRM (free, no API key).
  /// Returns a list of LatLng waypoints along the route.
  Future<List<List<double>>> _fetchRouteFromOSRM(
    double originLat,
    double originLng,
    double destLat,
    double destLng,
  ) async {
    final url =
        'https://router.project-osrm.org/route/v1/driving/'
        '$originLng,$originLat;$destLng,$destLat'
        '?overview=full&geometries=geojson';

    final response = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      throw Exception('OSRM returned ${response.statusCode}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final routes = data['routes'] as List?;

    if (routes == null || routes.isEmpty) {
      throw Exception('No route found from OSRM');
    }

    final geometry = routes[0]['geometry'] as Map<String, dynamic>;
    final coordinates = geometry['coordinates'] as List;

    // OSRM returns [lng, lat], we need [lat, lng]
    return coordinates
        .map<List<double>>(
          (c) => [(c as List)[1] as double, c[0] as double],
        )
        .toList();
  }

  /// Sample N evenly-spaced waypoints along the route polyline.
  /// This ensures we cover the entire route without overloading the API.
  List<List<double>> _sampleWaypoints(
    List<List<double>> routePoints, {
    int maxWaypoints = 5,
  }) {
    if (routePoints.length <= maxWaypoints) return routePoints;

    final step = routePoints.length / maxWaypoints;
    final sampled = <List<double>>[];

    for (int i = 0; i < maxWaypoints; i++) {
      sampled.add(routePoints[(i * step).floor()]);
    }

    return sampled;
  }

  /// OSRM Route API — accurate road distances, 100% FREE.
  ///
  /// Unlike OSRM Table API (which uses pre-computed shortcuts and is
  /// inaccurate), the Route API computes the ACTUAL driving route for each
  /// stop, giving distances that closely match Google Maps.
  ///
  /// With max 15 stops, we fire 15 lightweight parallel HTTP requests.
  /// Falls back to Haversine if all fail.
  Future<List<NearbyStop>> _enrichWithRoadDistances(
    List<NearbyStop> stops,
    double destLat,
    double destLng,
  ) async {
    if (stops.isEmpty) return stops;

    try {
      // Fire all route requests in parallel for speed
      final futures = stops.map((stop) async {
        try {
          final url =
              'https://router.project-osrm.org/route/v1/driving/'
              '$destLng,$destLat;${stop.lng},${stop.lat}'
              '?overview=false'; // We only need distance, skip geometry

          final response = await http
              .get(Uri.parse(url))
              .timeout(const Duration(seconds: 6));

          if (response.statusCode == 200) {
            final data = jsonDecode(response.body) as Map<String, dynamic>;
            if (data['code'] == 'Ok') {
              final routes = data['routes'] as List;
              if (routes.isNotEmpty) {
                final distance =
                    (routes[0] as Map<String, dynamic>)['distance'] as num;
                return distance.toDouble();
              }
            }
          }
        } catch (_) {
          // Individual stop failure — will keep Haversine for this one
        }
        return null; // Signal to keep Haversine
      }).toList();

      final roadDistances = await Future.wait(futures);

      final enriched = <NearbyStop>[];
      int enrichedCount = 0;

      for (int i = 0; i < stops.length; i++) {
        final roadDist = roadDistances[i];
        if (roadDist != null && roadDist > 0) {
          enriched.add(stops[i].copyWith(distanceMeters: roadDist));
          enrichedCount++;
        } else {
          enriched.add(stops[i]); // Keep Haversine for failed lookups
        }
      }

      AppLogger.info(
        'OSRM Route API: enriched $enrichedCount/${stops.length} stops '
        'with actual road distances (FREE)',
      );
      return enriched;
    } catch (e) {
      AppLogger.warning('Road distance enrichment failed: $e');
      return stops; // Graceful Haversine fallback
    }
  }



  /// Calculate distance between two points using Haversine formula (meters).
  double _haversine(double lat1, double lng1, double lat2, double lng2) {
    const earthRadius = 6371000.0;
    final dLat = _toRadians(lat2 - lat1);
    final dLng = _toRadians(lng2 - lng1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_toRadians(lat1)) *
            cos(_toRadians(lat2)) *
            sin(dLng / 2) *
            sin(dLng / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadius * c;
  }

  double _toRadians(double deg) => deg * pi / 180;

  /// Find the minimum distance from a point to any point on the route.
  double _distanceToRoute(
    double lat,
    double lng,
    List<List<double>> routePoints,
  ) {
    double minDist = double.infinity;
    for (final rp in routePoints) {
      final d = _haversine(lat, lng, rp[0], rp[1]);
      if (d < minDist) minDist = d;
    }
    return minDist;
  }

  /// Distributed Sampling: Pick a diverse set of stops across the entire radius.
  List<NearbyStop> _distributedSample(
    List<NearbyStop> stops,
    double maxRadiusMeters,
  ) {
    if (stops.length <= _maxResults) return stops;

    stops.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));

    final near =
        stops.where((s) => s.distanceMeters <= maxRadiusMeters * 0.2).toList();
    final mid = stops
        .where(
          (s) =>
              s.distanceMeters > maxRadiusMeters * 0.2 &&
              s.distanceMeters <= maxRadiusMeters * 0.7,
        )
        .toList();
    final far =
        stops.where((s) => s.distanceMeters > maxRadiusMeters * 0.7).toList();

    const perZone = _maxResults ~/ 3;
    final result = <NearbyStop>[];

    result.addAll(near.take(perZone));
    result.addAll(mid.take(perZone));
    result.addAll(far.take(perZone));

    if (result.length < _maxResults) {
      final remaining = stops.where((s) => !result.contains(s)).toList();
      result.addAll(remaining.take(_maxResults - result.length));
    }

    return result
      ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
  }

  /// FAANG-level Route-Aware Fetch.
  ///
  /// Flow:
  ///   1. Get user's GPS position
  ///   2. Fetch driving route via OSRM
  ///   3. Sample waypoints along the route
  ///   4. Build an Overpass "around" query using those waypoints
  ///   5. Filter results to only include POIs within the route corridor
  ///   6. Cache in L1 + L2
  Future<List<NearbyStop>> fetchNearbyStops({
    required double lat,
    required double lng,
    required int radiusKm,
  }) async {
    final key = _cacheKey(lat, lng, radiusKm);

    // ── L1: In-memory cache ──────────────────────────────
    final memEntry = _memoryCache[key];
    if (memEntry != null && !memEntry.isExpired) {
      AppLogger.debug('L1 cache HIT: $key');
      return memEntry.stops;
    }

    // ── Request deduplication ─────────────────────────────
    if (_inflightRequests.containsKey(key)) {
      AppLogger.debug('Dedup: reusing inflight request for $key');
      return _inflightRequests[key]!;
    }

    final future = _fetchWithFallback(lat, lng, radiusKm, key);
    _inflightRequests[key] = future;

    try {
      return await future;
    } finally {
      _inflightRequests.remove(key);
    }
  }

  Future<List<NearbyStop>> _fetchWithFallback(
    double lat,
    double lng,
    int radiusKm,
    String key,
  ) async {
    // ── L2: SharedPreferences persistent cache ───────────
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(key);
      final timestamp = prefs.getInt('${key}_ts');

      if (cached != null && timestamp != null) {
        final age = DateTime.now().millisecondsSinceEpoch - timestamp;
        if (age < _cacheTTL.inMilliseconds) {
          final stops = NearbyStop.decodeList(cached);
          _memoryCache[key] = _CacheEntry(stops: stops);
          AppLogger.debug('L2 cache HIT: $key (age: ${age ~/ 1000}s)');
          return stops;
        }
      }
    } catch (e) {
      AppLogger.warning('L2 cache read failed: $e');
    }

    // ── L3: Live Route-Aware API call ─────────────────────
    try {
      final stops = await _fetchRouteAware(lat, lng, radiusKm);

      // Cache in L1 + L2
      _memoryCache[key] = _CacheEntry(stops: stops);
      _persistToL2(key, stops);

      return stops;
    } on LocationException {
      rethrow; // Surface GPS errors directly to the user
    } catch (e) {
      AppLogger.error('Route-aware fetch failed', error: e);

      // ── Fallback: try circular fetch ────────────────────
      try {
        AppLogger.info('Falling back to circular search');
        final stops = await _fetchFromAPICircular(lat, lng, radiusKm);
        _memoryCache[key] = _CacheEntry(stops: stops);
        _persistToL2(key, stops);
        return stops;
      } catch (e2) {
        AppLogger.error('Circular fallback also failed', error: e2);
      }

      // ── Fallback: stale L2 data ────────────────────────
      try {
        final prefs = await SharedPreferences.getInstance();
        final stale = prefs.getString(key);
        if (stale != null) {
          AppLogger.info('Fallback: using stale L2 cache');
          return NearbyStop.decodeList(stale);
        }
      } catch (_) {}

      AppLogger.warning('All layers failed — returning empty');
      return [];
    }
  }

  /// Route-Aware POI Discovery.
  ///
  /// 1. Get user GPS
  /// 2. Fetch OSRM route
  /// 3. Sample waypoints
  /// 4. Query Overpass along those waypoints
  /// 5. Filter to corridor
  Future<List<NearbyStop>> _fetchRouteAware(
    double destLat,
    double destLng,
    int radiusKm,
  ) async {
    // Step 1: Check Location Services & Permissions
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationException('GPS is disabled. Please turn on Location to discover stops along your route.');
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw const LocationException('Location permission denied. GPS is required for route tracking.');
      }
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationException('Location permissions are permanently denied. Please enable them in App Settings.');
    }

    // Step 1b: Get user's current position
    final position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
    final userLat = position.latitude;
    final userLng = position.longitude;

    AppLogger.info(
      'Route-Aware: user at ($userLat, $userLng) → dest ($destLat, $destLng)',
    );

    // Step 2: Fetch driving route via OSRM (free)
    final routePoints = await _fetchRouteFromOSRM(
      userLat,
      userLng,
      destLat,
      destLng,
    );

    AppLogger.info(
      'OSRM route: ${routePoints.length} points',
    );

    // Step 3: Sample waypoints along the route for Overpass query
    final waypoints = _sampleWaypoints(routePoints, maxWaypoints: 6);

    // Step 4: Build corridor-based Overpass query
    final corridorRadius = min(radiusKm * 1000, 1500).toInt(); // max 1.5km corridor
    final aroundCoords = waypoints
        .map((wp) => '${wp[0]},${wp[1]}')
        .join(',');

    final query = '''
[out:json][timeout:15];
(
  node["amenity"~"bus_station|hospital|clinic|place_of_worship|school|college|fuel"](around:$corridorRadius,$aroundCoords);
  node["highway"="bus_stop"]["name"](around:$corridorRadius,$aroundCoords);
  node["railway"~"station|halt"]["name"](around:$corridorRadius,$aroundCoords);
  node["shop"~"supermarket|mall"]["name"](around:$corridorRadius,$aroundCoords);
);
out body;
''';

    // Step 5: Execute Overpass query with retries
    Exception? lastError;

    for (int attempt = 0; attempt < _maxRetries; attempt++) {
      try {
        if (attempt > 0) {
          final delay = Duration(milliseconds: 500 * pow(2, attempt).toInt());
          AppLogger.debug('Retry #$attempt after ${delay.inMilliseconds}ms');
          await Future.delayed(delay);
        }

        final response = await http
            .post(
              Uri.parse('https://overpass-api.de/api/interpreter'),
              body: {'data': query},
            )
            .timeout(_requestTimeout);

        if (response.statusCode != 200) {
          throw HttpException('Overpass returned ${response.statusCode}');
        }

        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final elements = data['elements'] as List? ?? [];

        // Step 6: Parse and filter to route corridor
        final allStops = elements
            .where(
              (e) =>
                  e['tags'] != null &&
                  (e['tags']['name'] != null || e['tags']['amenity'] != null),
            )
            .map(
              (e) => NearbyStop.fromOverpassElement(
                e as Map<String, dynamic>,
                refLat: destLat,
                refLng: destLng,
              ),
            )
            .toList();

        // Filter: only keep POIs within the corridor of the route
        final corridorStops = allStops.where((stop) {
          final distToRoute =
              _distanceToRoute(stop.lat, stop.lng, routePoints);
          return distToRoute <= _defaultCorridorWidth;
        }).toList();

        // Distributed sampling for diversity
        final routeDistance = _haversine(
          userLat,
          userLng,
          destLat,
          destLng,
        );
        final sampledStops =
            _distributedSample(corridorStops, routeDistance);

        // Step 7: Enrich with REAL road distances from OSRM Table API
        final enrichedStops = await _enrichWithRoadDistances(
          sampledStops,
          destLat,
          destLng,
        );

        // Re-sort by road distance
        enrichedStops.sort(
          (a, b) => a.distanceMeters.compareTo(b.distanceMeters),
        );

        AppLogger.info(
          'Route-Aware: ${elements.length} raw → '
          '${corridorStops.length} in corridor → '
          '${enrichedStops.length} final (road distances)',
        );
        return enrichedStops;
      } on TimeoutException {
        lastError = TimeoutException('Overpass timeout on attempt $attempt');
      } catch (e) {
        lastError = e is Exception ? e : Exception(e.toString());
      }
    }

    throw lastError ?? Exception('Unknown API error');
  }

  /// Legacy circular fetch (fallback only).
  Future<List<NearbyStop>> _fetchFromAPICircular(
    double lat,
    double lng,
    int radiusKm,
  ) async {
    final radiusMeters = radiusKm * 1000;

    final query = '''
[out:json][timeout:10];
(
  node["amenity"~"bus_station|hospital|clinic|place_of_worship|school|college|fuel"](around:$radiusMeters,$lat,$lng);
  node["highway"="bus_stop"]["name"](around:$radiusMeters,$lat,$lng);
  node["railway"~"station|halt"]["name"](around:$radiusMeters,$lat,$lng);
  node["shop"~"supermarket|mall"]["name"](around:$radiusMeters,$lat,$lng);
);
out body;
''';

    Exception? lastError;

    for (int attempt = 0; attempt < _maxRetries; attempt++) {
      try {
        if (attempt > 0) {
          final delay = Duration(milliseconds: 500 * pow(2, attempt).toInt());
          await Future.delayed(delay);
        }

        final response = await http
            .post(
              Uri.parse('https://overpass-api.de/api/interpreter'),
              body: {'data': query},
            )
            .timeout(_requestTimeout);

        if (response.statusCode != 200) {
          throw HttpException('Overpass returned ${response.statusCode}');
        }

        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final elements = data['elements'] as List? ?? [];

        final allStops = elements
            .where(
              (e) =>
                  e['tags'] != null &&
                  (e['tags']['name'] != null || e['tags']['amenity'] != null),
            )
            .map(
              (e) => NearbyStop.fromOverpassElement(
                e as Map<String, dynamic>,
                refLat: lat,
                refLng: lng,
              ),
            )
            .toList();

        final sampledStops =
            _distributedSample(allStops, radiusMeters.toDouble());

        AppLogger.info(
          'Circular fallback: ${elements.length} raw → ${sampledStops.length} stops',
        );
        return sampledStops;
      } on TimeoutException {
        lastError = TimeoutException('Overpass timeout on attempt $attempt');
      } catch (e) {
        lastError = e is Exception ? e : Exception(e.toString());
      }
    }

    throw lastError ?? Exception('Unknown API error');
  }

  /// Persist to SharedPreferences (L2) in background.
  void _persistToL2(String key, List<NearbyStop> stops) {
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString(key, NearbyStop.encodeList(stops));
      prefs.setInt('${key}_ts', DateTime.now().millisecondsSinceEpoch);
      AppLogger.debug('L2 cache WRITE: $key');
    }).catchError((e) {
      AppLogger.warning('L2 cache write failed: $e');
    });
  }

  /// Evict all cached data (for testing / debugging).
  Future<void> clearCache() async {
    _memoryCache.clear();
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith(_cachePrefix));
    for (final key in keys) {
      await prefs.remove(key);
    }
    AppLogger.info('NearbyStops cache cleared');
  }
}

/// Minimal exception for HTTP errors.
class HttpException implements Exception {
  HttpException(this.message);
  final String message;

  @override
  String toString() => 'HttpException: $message';
}

/// In-memory cache entry with TTL.
class _CacheEntry {
  _CacheEntry({required this.stops}) : createdAt = DateTime.now();

  final List<NearbyStop> stops;
  final DateTime createdAt;

  bool get isExpired =>
      DateTime.now().difference(createdAt) > NearbyStopsService._cacheTTL;
}

/// Custom exception for GPS/Location issues.
class LocationException implements Exception {
  const LocationException(this.message);
  final String message;

  @override
  String toString() => message;
}
