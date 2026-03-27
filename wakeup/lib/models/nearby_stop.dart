/// nearby_stop.dart — Immutable model for intermediate checkpoint stops.
///
/// Represents a POI discovered via Overpass API within a user-selected radius.
/// All instances are value-typed and safe for use in Flutter widget trees.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

// =============================================================================
// StopType
// =============================================================================

/// Categorises a [NearbyStop] for icon and label rendering in the UI.
///
/// Evaluation in [fromOsmTags] follows specificity-first order — more-concrete
/// checks always precede generic category fallbacks.
enum StopType {
  busStop('Bus Stop', Icons.directions_bus_filled_rounded),
  trainStation('Train Station', Icons.train_rounded),
  hospital('Hospital', Icons.medical_services_rounded),
  hinduTemple('Hindu Temple', Icons.temple_hindu_rounded),
  church('Church', Icons.church_rounded),
  mosque('Mosque', Icons.mosque_rounded),
  placeOfWorship('Religious Site', Icons.place_rounded),
  school('School', Icons.school_rounded),
  market('Market', Icons.shopping_basket_rounded),
  fuelStation('Petrol Station', Icons.local_gas_station_rounded),
  unknown('Stop', Icons.location_on_rounded);

  const StopType(this.label, this.icon);

  /// Human-readable display label shown in the UI.
  final String label;

  /// Material icon representing this category.
  final IconData icon;

  // ---------------------------------------------------------------------------
  // Factory
  // ---------------------------------------------------------------------------

  /// Derives the most appropriate [StopType] from a raw OSM tag map.
  ///
  /// Evaluation order is intentional: fuel detection must precede the generic
  /// `amenity == 'fuel'` path, and religion-specific worship types must be
  /// resolved before falling back to the generic [placeOfWorship].
  static StopType fromOsmTags(Map<String, dynamic> tags) {
    final String amenity = _tagValue(tags, 'amenity');
    final String highway = _tagValue(tags, 'highway');
    final String railway = _tagValue(tags, 'railway');
    final String shop = _tagValue(tags, 'shop');
    final String religion = _tagValue(tags, 'religion');
    final String brand = _tagValue(tags, 'brand');

    // ── Fuel / petrol stations ──────────────────────────────────────────────
    if (_isFuelStation(amenity: amenity, shop: shop, brand: brand)) {
      return fuelStation;
    }

    // ── Transit ─────────────────────────────────────────────────────────────
    if (highway == 'bus_stop' ||
        amenity == 'bus_station' ||
        amenity == 'bus_stop') {
      return busStop;
    }
    if (railway == 'station' ||
        railway == 'halt' ||
        amenity == 'train_station') {
      return trainStation;
    }

    // ── Healthcare ───────────────────────────────────────────────────────────
    if (amenity == 'hospital' || amenity == 'clinic' || amenity == 'doctors') {
      return hospital;
    }

    // ── Education ────────────────────────────────────────────────────────────
    if (amenity == 'school' ||
        amenity == 'college' ||
        amenity == 'university') {
      return school;
    }

    // ── Retail ───────────────────────────────────────────────────────────────
    if (shop == 'supermarket' || shop == 'mall' || shop == 'marketplace') {
      return market;
    }

    // ── Places of worship (religion-specific resolution) ─────────────────────
    if (amenity == 'place_of_worship') {
      return switch (religion) {
        'hindu' || 'jain' => hinduTemple,
        'christian' => church,
        'muslim' => mosque,
        _ => placeOfWorship,
      };
    }

    return unknown;
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// Safely extracts, trims, and lowercases an OSM tag value.
  static String _tagValue(Map<String, dynamic> tags, String key) =>
      (tags[key] as String? ?? '').trim().toLowerCase();

  /// Returns `true` when the combined OSM fields indicate a fuel/petrol station.
  ///
  /// Covers: standard amenity values, shop tags, and a curated set of Indian
  /// and global petroleum brand keywords.
  static bool _isFuelStation({
    required String amenity,
    required String shop,
    required String brand,
  }) {
    if (amenity == 'fuel' || amenity == 'fuel_station') return true;
    if (shop == 'gas' || shop == 'fuel') return true;

    // Petroleum brand keyword list — Indian PSU brands + global operators.
    const Set<String> fuelBrandKeywords = {
      // Indian PSU brands
      'iocl', 'indian oil', 'bpcl', 'bharat petroleum',
      'hpcl', 'hindustan petroleum',
      // Private / new entrants
      'nayara', 'essar oil', 'reliance fuel',
      // Global
      'shell', 'total', 'bp', 'petroleum', 'petro',
    };

    return fuelBrandKeywords.any(brand.contains);
  }
}

// =============================================================================
// NearbyStop
// =============================================================================

/// An immutable, cacheable model for a POI stop along a journey.
///
/// ### Equality
/// Two [NearbyStop] instances are considered equal when they share the same
/// OSM [id]. The mutable UI-state flags ([isSelected], [isReached]) do **not**
/// participate in equality or hashing, keeping Set/Map lookups stable as state
/// evolves.
///
/// ### Serialisation
/// Round-trips safely through [toJson] / [fromJson] for SharedPreferences
/// caching. Use [encodeList] / [decodeList] for list persistence.
@immutable
class NearbyStop {
  const NearbyStop({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.type,
    required this.distanceMeters,
    this.isSelected = false,
    this.isReached = false,
  });

  /// Unique OSM node/way/relation identifier.
  final String id;

  /// Sanitised, human-readable display name.
  final String name;

  /// WGS-84 latitude.
  final double lat;

  /// WGS-84 longitude.
  final double lng;

  /// Semantic category used for icon/label rendering.
  final StopType type;

  /// Straight-line distance in metres from the reference coordinate.
  final double distanceMeters;

  /// Whether the user has explicitly selected this stop as a waypoint.
  final bool isSelected;

  /// Whether the user's device has passed within arrival proximity of this stop.
  final bool isReached;

  // ---------------------------------------------------------------------------
  // Factories
  // ---------------------------------------------------------------------------

  /// Constructs a [NearbyStop] from a raw Overpass API JSON element.
  ///
  /// [refLat] and [refLng] define the reference coordinate for the distance
  /// calculation — typically the user's current position or the route origin.
  factory NearbyStop.fromOverpassElement(
    Map<String, dynamic> element, {
    required double refLat,
    required double refLng,
  }) {
    final tags = (element['tags'] as Map<String, dynamic>?) ?? const {};
    final double lat = (element['lat'] as num).toDouble();
    final double lng = (element['lon'] as num).toDouble();

    return NearbyStop(
      id: element['id'].toString(),
      name: _parseName(tags),
      lat: lat,
      lng: lng,
      type: StopType.fromOsmTags(tags),
      distanceMeters: Geolocator.distanceBetween(refLat, refLng, lat, lng),
    );
  }

  /// Deserialises a [NearbyStop] from a cached JSON map.
  ///
  /// Throws [TypeError] or [RangeError] on malformed input — callers should
  /// guard with try/catch when reading from persistent storage.
  factory NearbyStop.fromJson(Map<String, dynamic> json) {
    return NearbyStop(
      id: json['id'] as String,
      name: json['name'] as String,
      lat: (json['lat'] as num).toDouble(),
      lng: (json['lng'] as num).toDouble(),
      type: StopType.values[json['type'] as int],
      distanceMeters: (json['distanceMeters'] as num).toDouble(),
      isSelected: json['isSelected'] as bool? ?? false,
      isReached: json['isReached'] as bool? ?? false,
    );
  }

  // ---------------------------------------------------------------------------
  // Convenience getters
  // ---------------------------------------------------------------------------

  /// Formatted distance string: metres below 1 km, kilometres above.
  ///
  /// Examples: `"450 m"`, `"1.3 km"`.
  String get distanceLabel {
    if (distanceMeters < 1000) {
      return '${distanceMeters.toStringAsFixed(0)} m';
    }
    return '${(distanceMeters / 1000).toStringAsFixed(1)} km';
  }

  // ---------------------------------------------------------------------------
  // Serialisation
  // ---------------------------------------------------------------------------

  /// Serialises this instance to a JSON-compatible map.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'lat': lat,
        'lng': lng,
        'type': type.index,
        'distanceMeters': distanceMeters,
        'isSelected': isSelected,
        'isReached': isReached,
      };

  /// Encodes [stops] to a compact JSON string suitable for SharedPreferences.
  static String encodeList(List<NearbyStop> stops) =>
      jsonEncode([for (final s in stops) s.toJson()]);

  /// Decodes a JSON string produced by [encodeList] back to a typed list.
  static List<NearbyStop> decodeList(String encoded) {
    final raw = jsonDecode(encoded) as List<dynamic>;
    return [
      for (final e in raw) NearbyStop.fromJson(e as Map<String, dynamic>),
    ];
  }

  // ---------------------------------------------------------------------------
  // CopyWith
  // ---------------------------------------------------------------------------

  /// Returns a new [NearbyStop] with only the supplied fields replaced.
  NearbyStop copyWith({
    String? id,
    String? name,
    double? lat,
    double? lng,
    StopType? type,
    double? distanceMeters,
    bool? isSelected,
    bool? isReached,
  }) {
    return NearbyStop(
      id: id ?? this.id,
      name: name ?? this.name,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      type: type ?? this.type,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      isSelected: isSelected ?? this.isSelected,
      isReached: isReached ?? this.isReached,
    );
  }

  // ---------------------------------------------------------------------------
  // Name parsing — private
  // ---------------------------------------------------------------------------

  /// Extracts and sanitises a display name from an OSM tag map.
  ///
  /// Priority order:
  ///   1. `name` → `official_name` → `int_name` → `name:en`
  ///   2. If the extracted value is absent, empty, or an OSM tag literal
  ///      (contains underscores but no spaces), fall back to semantic derivation
  ///      via [_fallbackName].
  ///   3. Valid names are normalised to Title Case via [_toTitleCase].
  static String _parseName(Map<String, dynamic> tags) {
    final String? raw = tags['name'] as String? ??
        tags['official_name'] as String? ??
        tags['int_name'] as String? ??
        tags['name:en'] as String?;

    final trimmed = raw?.trim() ?? '';

    if (trimmed.isEmpty || _isOsmTagLiteral(trimmed)) {
      return _fallbackName(tags);
    }

    return _toTitleCase(trimmed);
  }

  /// Returns `true` when [value] looks like a raw OSM tag value rather than a
  /// meaningful place name — e.g. `"place_of_worship"`, `"fuel_station"`.
  ///
  /// Heuristic: contains an underscore AND contains no spaces.
  static bool _isOsmTagLiteral(String value) =>
      value.contains('_') && !value.contains(' ');

  /// Derives a human-readable name purely from OSM semantic tags when no
  /// explicit name field is available.
  static String _fallbackName(Map<String, dynamic> tags) {
    final String amenity = (tags['amenity'] as String? ?? '').toLowerCase();
    final String religion = (tags['religion'] as String? ?? '').toLowerCase();
    final String brand = (tags['brand'] as String? ?? '').trim();
    final String operator = (tags['operator'] as String? ?? '').trim();

    if (amenity == 'place_of_worship') {
      return switch (religion) {
        'hindu' => 'Hindu Temple',
        'christian' => 'Church',
        'muslim' => 'Mosque',
        'sikh' => 'Gurudwara',
        'jain' => 'Jain Temple',
        'buddhist' => 'Buddhist Temple',
        _ => 'Religious Site',
      };
    }

    if (amenity == 'fuel' || amenity == 'fuel_station') {
      if (brand.isNotEmpty) return brand;
      if (operator.isNotEmpty) return operator;
      return 'Petrol Station';
    }

    return switch (amenity) {
      'hospital' => 'Hospital',
      'clinic' => 'Clinic',
      'doctors' => 'Medical Centre',
      'school' => 'School',
      'college' => 'College',
      'university' => 'University',
      'bus_stop' || 'bus_station' => 'Bus Stop',
      _ => 'Nearby Stop',
    };
  }

  /// Converts [input] to Title Case, lower-casing a curated set of
  /// prepositions and conjunctions that should not be capitalised mid-phrase.
  ///
  /// The first word is always capitalised regardless of the word list.
  static String _toTitleCase(String input) {
    // Words that should remain lowercase unless they open the string.
    const Set<String> lowerWords = {
      'a',
      'an',
      'the',
      'and',
      'but',
      'or',
      'nor',
      'of',
      'in',
      'on',
      'at',
      'to',
      'for',
      'by',
      'up',
      'off',
    };

    final List<String> words =
        input.replaceAll('_', ' ').trim().split(RegExp(r'\s+'));

    return List<String>.generate(words.length, (i) {
      final word = words[i];
      if (word.isEmpty) return '';
      final lower = word.toLowerCase();
      if (i == 0 || !lowerWords.contains(lower)) {
        return lower[0].toUpperCase() + lower.substring(1);
      }
      return lower;
    }).join(' ');
  }

  // ---------------------------------------------------------------------------
  // Object overrides
  // ---------------------------------------------------------------------------

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is NearbyStop && id == other.id);

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'NearbyStop('
      'id: $id, '
      'name: "$name", '
      'type: ${type.label}, '
      'dist: $distanceLabel, '
      'selected: $isSelected, '
      'reached: $isReached'
      ')';
}
