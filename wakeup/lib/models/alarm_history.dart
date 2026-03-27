import 'package:google_maps_flutter/google_maps_flutter.dart';

class AlarmHistory {
  final String id;
  final String placeId;
  final String name;
  final String? address;
  final double latitude;
  final double longitude;
  final int bufferMinutes;
  final DateTime createdAt;

  AlarmHistory({
    required this.id,
    required this.placeId,
    required this.name,
    this.address,
    required this.latitude,
    required this.longitude,
    required this.bufferMinutes,
    required this.createdAt,
  });

  LatLng get position => LatLng(latitude, longitude);

  factory AlarmHistory.fromMap(Map<String, dynamic> map) {
    return AlarmHistory(
      id: map['id'] as String,
      placeId: map['place_id'] as String,
      name: map['name'] as String,
      address: map['address'] as String?,
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      bufferMinutes: (map['buffer_minutes'] as num).toInt(),
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'place_id': placeId,
      'name': name,
      'address': address,
      'latitude': latitude,
      'longitude': longitude,
      'buffer_minutes': bufferMinutes,
    };
  }
}
