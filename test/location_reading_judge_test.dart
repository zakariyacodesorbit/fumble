import 'package:flutter_test/flutter_test.dart';
import 'package:fumble/services/location/location_reading.dart';

void main() {
  final now = DateTime.utc(2026, 12, 17, 12);

  LocationReading sample({
    double accuracy = 12,
    Duration age = const Duration(seconds: 2),
  }) {
    return LocationReading(
      latitude: 25.2,
      longitude: 55.27,
      accuracyMeters: accuracy,
      timestamp: now.subtract(age),
    );
  }

  test('accepts a fresh fix inside 30 meters', () {
    expect(
      LocationReadingJudge.judge(sample(), now: now),
      LocationReadingQuality.acceptable,
    );
  });

  test('rejects a fix wider than 30 meters', () {
    expect(
      LocationReadingJudge.judge(sample(accuracy: 48), now: now),
      LocationReadingQuality.inaccurate,
    );
  });

  test('rejects an unknown accuracy of 0', () {
    expect(
      LocationReadingJudge.judge(sample(accuracy: 0), now: now),
      LocationReadingQuality.inaccurate,
    );
  });

  test('rejects a stale cached fix even when it looks precise', () {
    expect(
      LocationReadingJudge.judge(
        sample(age: const Duration(minutes: 3)),
        now: now,
      ),
      LocationReadingQuality.stale,
    );
  });

  test('rejects coordinates that cannot be a real place', () {
    expect(
      LocationReadingJudge.judge(
        LocationReading(
          latitude: 120,
          longitude: 55,
          accuracyMeters: 8,
          timestamp: now,
        ),
        now: now,
      ),
      LocationReadingQuality.invalid,
    );
  });
}
