/// Place search result model for Google Places API.
library;

class PlaceSearchResult {
  const PlaceSearchResult({
    required this.placeId,
    required this.description,
    this.mainText,
    this.secondaryText,
    this.distanceMeters,
  });

  factory PlaceSearchResult.fromJson(Map<String, dynamic> json) {
    final structured = json['structured_formatting'] as Map<String, dynamic>?;
    return PlaceSearchResult(
      placeId: json['place_id'] as String,
      description: json['description'] as String,
      mainText: structured?['main_text'] as String?,
      secondaryText: structured?['secondary_text'] as String?,
      distanceMeters: (json['distance_meters'] as num?)?.toInt(),
    );
  }

  final String placeId;
  final String description;
  final String? mainText;
  final String? secondaryText;
  final int? distanceMeters;
}

/// Detailed place information with coordinates.
class PlaceDetail {
  const PlaceDetail({
    required this.placeId,
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
  });

  factory PlaceDetail.fromJson(Map<String, dynamic> json) {
    final result = json['result'] as Map<String, dynamic>;
    final geometry = result['geometry'] as Map<String, dynamic>;
    final location = geometry['location'] as Map<String, dynamic>;

    return PlaceDetail(
      placeId: json['result']?['place_id'] as String? ?? '',
      name: result['name'] as String? ?? '',
      address: result['formatted_address'] as String? ?? '',
      latitude: (location['lat'] as num).toDouble(),
      longitude: (location['lng'] as num).toDouble(),
    );
  }

  final String placeId;
  final String name;
  final String address;
  final double latitude;
  final double longitude;
}
