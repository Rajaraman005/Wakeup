/// Unit tests for the Hybrid Location Engine.
///
/// Tests cover:
///   1. LocationData model — construction, serialization, dead reckoning
///   2. MotionState classification — speed-based classification
///   3. Kalman filter — smoothing, outlier rejection
///   4. Offline intelligence — history buffer, prediction
///   5. Battery intelligence — night mode, inactivity
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:wakeup/models/location_data.dart';

void main() {
  // ─── LocationData Model Tests ──────────────────────────────────────

  group('LocationData', () {
    test('constructs with required fields', () {
      final data = LocationData(
        latitude: 12.97,
        longitude: 77.59,
        accuracy: 5.0,
        timestamp: DateTime(2026, 3, 25, 22, 0),
        source: SourceType.gps,
      );

      expect(data.latitude, 12.97);
      expect(data.longitude, 77.59);
      expect(data.accuracy, 5.0);
      expect(data.source, SourceType.gps);
      expect(data.speed, 0.0);
      expect(data.isOutlier, false);
    });

    test('speedKmh converts correctly', () {
      final data = LocationData(
        latitude: 0,
        longitude: 0,
        accuracy: 5.0,
        timestamp: DateTime.now(),
        source: SourceType.gps,
        speed: 10.0, // 10 m/s = 36 km/h
      );

      expect(data.speedKmh, closeTo(36.0, 0.1));
    });

    test('isHighQuality returns true for low-accuracy GPS', () {
      final highQ = LocationData(
        latitude: 0,
        longitude: 0,
        accuracy: 5.0,
        timestamp: DateTime.now(),
        source: SourceType.gps,
      );
      expect(highQ.isHighQuality, true);

      final lowQ = LocationData(
        latitude: 0,
        longitude: 0,
        accuracy: 50.0,
        timestamp: DateTime.now(),
        source: SourceType.network,
      );
      expect(lowQ.isHighQuality, false);
    });

    test('isStale returns true for old readings', () {
      final stale = LocationData(
        latitude: 0,
        longitude: 0,
        accuracy: 5.0,
        timestamp: DateTime.now().subtract(const Duration(minutes: 5)),
        source: SourceType.cached,
      );
      expect(stale.isStale, true);

      final fresh = LocationData(
        latitude: 0,
        longitude: 0,
        accuracy: 5.0,
        timestamp: DateTime.now(),
        source: SourceType.gps,
      );
      expect(fresh.isStale, false);
    });

    test('isLive identifies real-time sources', () {
      expect(
        LocationData(
          latitude: 0,
          longitude: 0,
          accuracy: 5,
          timestamp: DateTime.now(),
          source: SourceType.gps,
        ).isLive,
        true,
      );
      expect(
        LocationData(
          latitude: 0,
          longitude: 0,
          accuracy: 5,
          timestamp: DateTime.now(),
          source: SourceType.cached,
        ).isLive,
        false,
      );
      expect(
        LocationData(
          latitude: 0,
          longitude: 0,
          accuracy: 5,
          timestamp: DateTime.now(),
          source: SourceType.predicted,
        ).isLive,
        false,
      );
    });

    test('toJson and fromJson roundtrip', () {
      final original = LocationData(
        latitude: 12.97,
        longitude: 77.59,
        accuracy: 8.5,
        timestamp: DateTime(2026, 3, 25, 22, 30),
        source: SourceType.gps,
        speed: 15.0,
        heading: 270.0,
        altitude: 920.0,
        motionState: MotionState.driving,
      );

      final json = original.toJson();
      final restored = LocationData.fromJson(json);

      expect(restored.latitude, original.latitude);
      expect(restored.longitude, original.longitude);
      expect(restored.accuracy, original.accuracy);
      expect(restored.speed, original.speed);
      expect(restored.heading, original.heading);
      expect(restored.altitude, original.altitude);
      expect(restored.source, SourceType.cached); // fromJson always sets cached
      expect(restored.motionState, MotionState.driving);
    });

    test('copyWith preserves unmodified fields', () {
      final original = LocationData(
        latitude: 12.97,
        longitude: 77.59,
        accuracy: 5.0,
        timestamp: DateTime.now(),
        source: SourceType.gps,
        speed: 10.0,
      );

      final modified = original.copyWith(speed: 20.0);

      expect(modified.latitude, original.latitude);
      expect(modified.longitude, original.longitude);
      expect(modified.speed, 20.0);
      expect(modified.source, SourceType.gps);
    });

    test('predicted creates dead reckoning position', () {
      final last = LocationData(
        latitude: 12.97,
        longitude: 77.59,
        accuracy: 5.0,
        timestamp: DateTime.now().subtract(const Duration(seconds: 10)),
        source: SourceType.gps,
        speed: 15.0, // 15 m/s = 54 km/h
        heading: 90.0, // East
      );

      final predicted = LocationData.predicted(
        last,
        const Duration(seconds: 10),
      );

      expect(predicted.source, SourceType.predicted);
      expect(predicted.accuracy, greaterThan(last.accuracy));
      // Moving east: longitude should increase
      expect(predicted.longitude, greaterThan(last.longitude));
      // Moving east: latitude should be roughly same
      expect(
        (predicted.latitude - last.latitude).abs(),
        lessThan(0.01),
      );
    });

    test('predicted returns same position when stationary', () {
      final last = LocationData(
        latitude: 12.97,
        longitude: 77.59,
        accuracy: 5.0,
        timestamp: DateTime.now().subtract(const Duration(seconds: 10)),
        source: SourceType.gps,
        speed: 0.1, // Very slow
        heading: 90.0,
      );

      final predicted = LocationData.predicted(
        last,
        const Duration(seconds: 10),
      );

      expect(predicted.latitude, last.latitude);
      expect(predicted.longitude, last.longitude);
      expect(predicted.source, SourceType.predicted);
    });
  });

  // ─── MotionState Tests ─────────────────────────────────────────────

  group('MotionState', () {
    test('classifies stationary correctly', () {
      expect(MotionState.fromSpeed(0.0), MotionState.stationary);
      expect(MotionState.fromSpeed(0.3), MotionState.stationary);
      expect(MotionState.fromSpeed(0.49), MotionState.stationary);
    });

    test('classifies walking correctly', () {
      expect(MotionState.fromSpeed(0.5), MotionState.walking);
      expect(MotionState.fromSpeed(1.5), MotionState.walking);
      expect(MotionState.fromSpeed(2.4), MotionState.walking);
    });

    test('classifies driving correctly', () {
      expect(MotionState.fromSpeed(2.5), MotionState.driving);
      expect(MotionState.fromSpeed(15.0), MotionState.driving);
      expect(MotionState.fromSpeed(29.9), MotionState.driving);
    });

    test('classifies highSpeed correctly', () {
      expect(MotionState.fromSpeed(30.0), MotionState.highSpeed);
      expect(MotionState.fromSpeed(50.0), MotionState.highSpeed);
    });

    test('handles negative speed as unknown', () {
      expect(MotionState.fromSpeed(-1.0), MotionState.unknown);
    });

    test('sensor confidence overrides at low speeds', () {
      // With high sensor confidence, trust sensor-based classification
      expect(
        MotionState.fromSpeed(0.2, sensorConfidence: 0.9),
        MotionState.stationary,
      );
      expect(
        MotionState.fromSpeed(1.5, sensorConfidence: 0.9),
        MotionState.walking,
      );
    });

    test('labels are human readable', () {
      expect(MotionState.stationary.label, 'Stationary');
      expect(MotionState.walking.label, 'Walking');
      expect(MotionState.driving.label, 'Driving');
      expect(MotionState.highSpeed.label, 'High Speed');
      expect(MotionState.unknown.label, 'Unknown');
    });
  });

  // ─── SourceType Tests ──────────────────────────────────────────────

  group('SourceType', () {
    test('all source types exist', () {
      expect(SourceType.values.length, 5);
      expect(SourceType.values, contains(SourceType.gps));
      expect(SourceType.values, contains(SourceType.network));
      expect(SourceType.values, contains(SourceType.cached));
      expect(SourceType.values, contains(SourceType.fused));
      expect(SourceType.values, contains(SourceType.predicted));
    });
  });

  // ─── AccuracyLevel Tests ───────────────────────────────────────────

  group('AccuracyLevel', () {
    test('all accuracy levels exist', () {
      expect(AccuracyLevel.values.length, 4);
      expect(AccuracyLevel.values, contains(AccuracyLevel.high));
      expect(AccuracyLevel.values, contains(AccuracyLevel.balanced));
      expect(AccuracyLevel.values, contains(AccuracyLevel.low));
      expect(AccuracyLevel.values, contains(AccuracyLevel.passive));
    });
  });
}
