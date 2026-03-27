import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wakeup/models/place.dart';

final recentSearchesProvider = StateNotifierProvider<RecentSearchesNotifier, List<PlaceSearchResult>>((ref) {
  return RecentSearchesNotifier();
});

class RecentSearchesNotifier extends StateNotifier<List<PlaceSearchResult>> {
  RecentSearchesNotifier() : super([]) {
    fetchSearches();
  }

  final _supabase = Supabase.instance.client;

  Future<void> fetchSearches() async {
    if (_supabase.auth.currentUser == null) return;

    try {
      final response = await _supabase
          .from('recent_searches')
          .select()
          .order('created_at', ascending: false)
          .limit(3);

      final List<PlaceSearchResult> results = (response as List).map((row) {
        return PlaceSearchResult(
          placeId: row['place_id'] as String,
          description: row['main_text'] as String, // Fallback for interface matching
          mainText: row['main_text'] as String,
          secondaryText: row['secondary_text'] as String?,
          distanceMeters: (row['distance_meters'] as num?)?.toInt(),
        );
      }).toList();
      
      if (mounted) state = results;
    } catch (e) {
      // Background fail
    }
  }

  /// Appends a new search, enforcing the 3 limit via Supabase RPC, then refreshes the stream.
  Future<void> addSearch(PlaceSearchResult place) async {
    if (_supabase.auth.currentUser == null) return;

    // Optimistically update
    final newList = [place, ...state];
    state = newList.take(3).toList();

    try {
      await _supabase.rpc('add_recent_search', params: {
        'p_place_id': place.placeId,
        'p_main_text': place.mainText ?? place.description,
        'p_secondary_text': place.secondaryText,
        'p_distance_meters': place.distanceMeters,
      });
      // Fetch fresh to ensure sync
      await fetchSearches();
    } catch (e) {
      // Silent fail
    }
  }
}
