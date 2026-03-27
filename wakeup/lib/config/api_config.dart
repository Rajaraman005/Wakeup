/// API configuration — loads keys securely.
///
/// IMPORTANT: Never hardcode API keys. Use one of:
/// 1. `--dart-define=MAPS_API_KEY=your_key` at build time
/// 2. Environment variables
/// 3. Firebase Remote Config (recommended for production)
///
/// Build command:
/// ```
/// flutter run --dart-define=MAPS_API_KEY=AIzaSy...
/// flutter build apk --dart-define=MAPS_API_KEY=AIzaSy...
/// ```
library;

import 'package:flutter_dotenv/flutter_dotenv.dart';

class ApiConfig {
  ApiConfig._();

  /// Google Maps API key loaded from .env file.
  static String get mapsApiKey => dotenv.env['MAPS_API_KEY'] ?? '';

  /// Google Directions API base URL.
  static const String directionsBaseUrl =
      'https://maps.googleapis.com/maps/api/directions/json';

  /// Google Places API base URL.
  static const String placesBaseUrl =
      'https://maps.googleapis.com/maps/api/place';

  /// Places Autocomplete endpoint.
  static String placesAutocompleteUrl(String input, {double? lat, double? lng}) {
    var url = '$placesBaseUrl/autocomplete/json'
        '?input=$input'
        '&key=$mapsApiKey'
        '&types=geocode|establishment';
    if (lat != null && lng != null) {
      url += '&origin=$lat,$lng';
    }
    return url;
  }

  /// Places Detail endpoint.
  static String placesDetailUrl(String placeId) =>
      '$placesBaseUrl/details/json'
      '?place_id=$placeId'
      '&fields=name,geometry,formatted_address'
      '&key=$mapsApiKey';

  /// Directions endpoint with traffic-aware ETA.
  static String directionsUrl({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
  }) =>
      '$directionsBaseUrl'
      '?origin=$originLat,$originLng'
      '&destination=$destLat,$destLng'
      '&departure_time=now'
      '&key=$mapsApiKey';

  /// Whether API key is configured.
  static bool get isConfigured => mapsApiKey.isNotEmpty;
}
