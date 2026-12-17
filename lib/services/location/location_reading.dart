/// One GPS sample, without a plugin dependency, so quality rules can be tested.
class LocationReading {
  const LocationReading({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.timestamp,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime timestamp;
}

enum LocationReadingQuality { acceptable, inaccurate, stale, invalid }

/// Decides whether a fix is fresh and tight enough to save as a meeting place.
abstract final class LocationReadingJudge {
  /// Uber-style target: a stable fix inside 30 meters.
  static const double targetAccuracyMeters = 30;

  /// A fix older than this is a cached reading, not a live one.
  static const Duration maxAge = Duration(seconds: 20);

  static LocationReadingQuality judge(
    LocationReading reading, {
    DateTime? now,
    double maxAccuracyMeters = targetAccuracyMeters,
    Duration maxAge = LocationReadingJudge.maxAge,
  }) {
    if (!reading.latitude.isFinite ||
        !reading.longitude.isFinite ||
        reading.latitude.abs() > 90 ||
        reading.longitude.abs() > 180 ||
        !reading.accuracyMeters.isFinite ||
        reading.accuracyMeters < 0) {
      return LocationReadingQuality.invalid;
    }

    final clock = now ?? DateTime.now();
    final age = clock.difference(reading.timestamp);
    // A few seconds of clock skew is normal. A large future stamp is not.
    if (age.isNegative) {
      if (age.abs() > const Duration(seconds: 5)) {
        return LocationReadingQuality.stale;
      }
    } else if (age > maxAge) {
      return LocationReadingQuality.stale;
    }

    // 0 means the platform did not report a real accuracy.
    if (reading.accuracyMeters == 0 ||
        reading.accuracyMeters > maxAccuracyMeters) {
      return LocationReadingQuality.inaccurate;
    }
    return LocationReadingQuality.acceptable;
  }
}
