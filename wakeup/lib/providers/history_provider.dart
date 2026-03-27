import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wakeup/models/alarm_history.dart';
import 'package:wakeup/models/place.dart';

final alarmHistoryProvider = StateNotifierProvider<AlarmHistoryNotifier, List<AlarmHistory>>((ref) {
  return AlarmHistoryNotifier();
});

class AlarmHistoryNotifier extends StateNotifier<List<AlarmHistory>> {
  AlarmHistoryNotifier() : super([]) {
    fetchHistory();
  }

  final _supabase = Supabase.instance.client;

  Future<void> fetchHistory() async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    try {
      final response = await _supabase
          .from('alarm_history')
          .select()
          .order('created_at', ascending: false)
          .limit(20);

      final results = (response as List).map((row) => AlarmHistory.fromMap(row)).toList();
      
      if (mounted) state = results;
    } catch (e) {
      // Background silencer for production
    }
  }

  /// Records a successful alarm activation in Supabase.
  Future<void> recordAlarm(PlaceDetail detail, int bufferMinutes) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    try {
      // Call the strict RPC to add history and enforce FIFO limit
      await _supabase.rpc('add_alarm_history', params: {
        'p_place_id': detail.placeId,
        'p_name': detail.name,
        'p_address': detail.address,
        'p_latitude': detail.latitude,
        'p_longitude': detail.longitude,
        'p_buffer_minutes': bufferMinutes,
      });

      // Refresh state to reflect the new entry instantly
      await fetchHistory();
    } catch (e) {
      // Fail gracefully
    }
  }
}
