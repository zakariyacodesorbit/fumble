import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:fumble/services/location/location_reading.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/view/screens/setting_screen/components/setting_actions.dart';

/// Lat/lng captured for a fumble (meeting place).
class FumbleLocation {
  const FumbleLocation({
    required this.latitude,
    required this.longitude,
  });

  final double latitude;
  final double longitude;

  GeoPoint toGeoPoint() => GeoPoint(latitude, longitude);

  Map<String, double> toMap() => {
        'latitude': latitude,
        'longitude': longitude,
      };

  factory FumbleLocation.fromGeoPoint(GeoPoint point) {
    return FumbleLocation(
      latitude: point.latitude,
      longitude: point.longitude,
    );
  }

  static FumbleLocation? fromFirestore(dynamic value) {
    if (value is GeoPoint) return FumbleLocation.fromGeoPoint(value);
    if (value is Map) {
      final lat = value['latitude'];
      final lng = value['longitude'];
      if (lat is num && lng is num) {
        return FumbleLocation(
          latitude: lat.toDouble(),
          longitude: lng.toDouble(),
        );
      }
    }
    return null;
  }

  factory FumbleLocation.fromPosition(Position position) {
    return FumbleLocation(
      latitude: position.latitude,
      longitude: position.longitude,
    );
  }

  factory FumbleLocation.fromReading(LocationReading reading) {
    return FumbleLocation(
      latitude: reading.latitude,
      longitude: reading.longitude,
    );
  }
}

/// Confirmed meeting pin. [address] is a label only and never replaces [location].
class ConfirmedFumblePlace {
  const ConfirmedFumblePlace({
    required this.location,
    this.address,
  });

  final FumbleLocation location;
  final String? address;
}

enum LocationAcquireFailure {
  permissionDenied,
  servicesDisabled,
  approximate,
  timedOut,
}

class LocationAcquireOutcome {
  const LocationAcquireOutcome({
    this.reading,
    this.acceptable = false,
    this.failure,
    this.approximate = false,
  });

  final LocationReading? reading;
  final bool acceptable;
  final LocationAcquireFailure? failure;
  final bool approximate;
}

/// Location permission + GPS helpers for onboarding country + fumble place.
abstract final class FumbleLocationService {
  /// Requests location when needed. Opens Settings if permanently denied.
  ///
  /// On iOS, system Location Services being off is reported as
  /// permanentlyDenied *before* any prompt — opening the app Settings page
  /// then shows no Location row. Always enable services first, then request.
  static Future<bool> ensurePermission(BuildContext context) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (!context.mounted) return false;
      final servicesOn = await ensureLocationServices(context);
      if (!servicesOn) return false;
    }

    var status = await Permission.locationWhenInUse.status;
    if (status.isGranted) return true;

    // notDetermined maps to denied — request the system dialog so iOS also
    // registers Fumble under Settings → Location.
    if (!status.isPermanentlyDenied && !status.isRestricted) {
      status = await Permission.locationWhenInUse.request();
      if (status.isGranted) return true;
    }

    if (status.isPermanentlyDenied || status.isDenied) {
      if (!context.mounted) return false;
      await _showPermissionSettingsSheet(context);
      return (await Permission.locationWhenInUse.status).isGranted;
    }
    return false;
  }

  static Future<void> _showPermissionSettingsSheet(BuildContext context) {
    return SettingActions.showConfirmSheet(
      context: context,
      title: AppConstant.locationPermissionTitle,
      description: AppConstant.locationPermissionSettings,
      primaryCta: AppConstant.openSettings,
      destructive: false,
      onPrimaryTap: openAppSettings,
    );
  }

  /// Opens the platform screen where location can be turned on.
  /// Android → location settings. iOS → app settings (Location appears after
  /// a permission request; Privacy → Location Services is not deep-linkable).
  static Future<bool> openDeviceLocationSettings() {
    if (Platform.isAndroid) {
      return Geolocator.openLocationSettings();
    }
    return openAppSettings();
  }

  /// Prompts to enable the system Location toggle when services are off.
  static Future<bool> ensureLocationServices(BuildContext context) async {
    if (await Geolocator.isLocationServiceEnabled()) return true;
    if (!context.mounted) return false;
    await SettingActions.showConfirmSheet(
      context: context,
      title: AppConstant.locationServicesTitle,
      description: Platform.isIOS
          ? AppConstant.locationServicesSettingsIos
          : AppConstant.locationServicesSettings,
      primaryCta: AppConstant.openSettings,
      destructive: false,
      onPrimaryTap: openDeviceLocationSettings,
    );
    return Geolocator.isLocationServiceEnabled();
  }

  static Future<bool> hasPermission() async {
    return Permission.locationWhenInUse.isGranted;
  }

  /// Info.plist purpose key for a one-time precise-location prompt on iOS.
  static const precisePurposeKey = 'FumblePreciseMeeting';

  /// Android Fused Location Provider, iOS Core Location, best navigation accuracy.
  ///
  /// [forceLocationManager] stays false so Android uses FusedLocationProviderClient.
  /// Background updates stay off.
  static LocationSettings navigationSettings() {
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        forceLocationManager: false,
        intervalDuration: const Duration(seconds: 1),
        maxUpdateAge: const Duration(seconds: 15),
      );
    }
    if (Platform.isIOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        activityType: ActivityType.otherNavigation,
        distanceFilter: 0,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: false,
        showBackgroundLocationIndicator: false,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
    );
  }

  static LocationReading readingFromPosition(Position position) {
    return LocationReading(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      timestamp: position.timestamp,
    );
  }

  /// Live fixes. Callers must already have permission and location services on.
  static Stream<LocationReading> watchFixes() {
    return Geolocator.getPositionStream(
      locationSettings: navigationSettings(),
    ).map(readingFromPosition);
  }

  /// Asks iOS for temporary precise location when the grant is approximate.
  /// Returns true when the platform still only offers an approximate fix.
  static Future<bool> requestPreciseIfNeeded() async {
    try {
      final accuracy = await Geolocator.getLocationAccuracy();
      if (accuracy != LocationAccuracyStatus.reduced) return false;
      // iOS can grant a temporary precise fix. Android keeps the approximate
      // grant until the person changes it in system settings.
      if (!Platform.isIOS) return true;
      final upgraded = await Geolocator.requestTemporaryFullAccuracy(
        purposeKey: precisePurposeKey,
      );
      return upgraded == LocationAccuracyStatus.reduced;
    } catch (e) {
      debugPrint('[FumbleLocation] precise request failed → $e');
      return false;
    }
  }

  /// Listens until a fresh fix is inside [maxAccuracyMeters], or [timeout].
  ///
  /// A stale or wide fix is never returned as acceptable. The best fresh but
  /// wide sample is returned only so the caller can show it and let the person
  /// move the pin. Silent saves must check [LocationAcquireOutcome.acceptable].
  static Future<LocationAcquireOutcome> acquire({
    Duration timeout = const Duration(seconds: 12),
    double maxAccuracyMeters = LocationReadingJudge.targetAccuracyMeters,
    Duration maxAge = LocationReadingJudge.maxAge,
  }) async {
    if (!await hasPermission()) {
      return const LocationAcquireOutcome(
        failure: LocationAcquireFailure.permissionDenied,
      );
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      return const LocationAcquireOutcome(
        failure: LocationAcquireFailure.servicesDisabled,
      );
    }

    final approximate = await requestPreciseIfNeeded();
    final completer = Completer<LocationAcquireOutcome>();
    LocationReading? bestFresh;
    StreamSubscription<LocationReading>? sub;
    Timer? timer;

    void finish(LocationAcquireOutcome outcome) {
      if (completer.isCompleted) return;
      timer?.cancel();
      unawaited(sub?.cancel());
      completer.complete(outcome);
    }

    timer = Timer(timeout, () {
      finish(
        LocationAcquireOutcome(
          reading: bestFresh,
          acceptable: false,
          failure: bestFresh == null
              ? LocationAcquireFailure.timedOut
              : (approximate
                  ? LocationAcquireFailure.approximate
                  : LocationAcquireFailure.timedOut),
          approximate: approximate,
        ),
      );
    });

    sub = watchFixes().listen(
      (reading) {
        final quality = LocationReadingJudge.judge(
          reading,
          maxAccuracyMeters: maxAccuracyMeters,
          maxAge: maxAge,
        );
        if (quality == LocationReadingQuality.acceptable) {
          finish(
            LocationAcquireOutcome(
              reading: reading,
              acceptable: true,
              approximate: approximate,
            ),
          );
          return;
        }
        if (quality == LocationReadingQuality.inaccurate) {
          final current = bestFresh;
          if (current == null ||
              reading.accuracyMeters < current.accuracyMeters) {
            bestFresh = reading;
          }
        }
      },
      onError: (Object error) {
        debugPrint('[FumbleLocation] watch failed → $error');
      },
    );

    return completer.future;
  }

  /// Meeting-place coordinates. Null unless the fix is fresh and within 30 m.
  static Future<FumbleLocation?> currentLocation() async {
    try {
      final outcome = await acquire();
      final reading = outcome.reading;
      if (!outcome.acceptable || reading == null) {
        debugPrint(
          '[FumbleLocation] currentLocation: not saved '
          '(${outcome.failure ?? 'wide'})',
        );
        return null;
      }
      debugPrint(
        '[FumbleLocation] currentLocation: ok '
        '(${reading.latitude}, ${reading.longitude}) '
        '±${reading.accuracyMeters.toStringAsFixed(0)}m',
      );
      return FumbleLocation.fromReading(reading);
    } catch (e) {
      debugPrint('[FumbleLocation] currentLocation: failed → $e');
      return null;
    }
  }

  /// A fresh but coarse fix, used only to suggest a phone country code.
  /// Still rejects a stale cache. Not used as a meeting pin.
  static Future<FumbleLocation?> freshCoarseLocation() async {
    try {
      final outcome = await acquire(
        timeout: const Duration(seconds: 8),
        maxAccuracyMeters: 5000,
        maxAge: const Duration(minutes: 2),
      );
      final reading = outcome.reading;
      if (!outcome.acceptable || reading == null) return null;
      return FumbleLocation.fromReading(reading);
    } catch (_) {
      return null;
    }
  }

  /// Request permission (if needed) then return current coordinates.
  static Future<FumbleLocation?> capture(
    BuildContext context, {
    bool promptIfDenied = true,
  }) async {
    if (!context.mounted) return null;
    final allowed = promptIfDenied
        // ignore: use_build_context_synchronously — guarded by mounted above
        ? await ensurePermission(context)
        : await hasPermission();
    if (!allowed) return null;
    if (!context.mounted) return null;
    if (promptIfDenied) {
      final servicesOn = await ensureLocationServices(context);
      if (!servicesOn) return null;
    }
    return currentLocation();
  }

  /// Forward-geocodes a place label to coordinates. Null when offline
  /// or the platform geocoder has no result.
  static Future<FumbleLocation?> fromAddress(String address) async {
    final query = address.trim();
    if (query.isEmpty || query == AppConstant.enterFumbleLocation) {
      return null;
    }
    try {
      final marks = await Geocoding().locationFromAddress(query);
      if (marks.isEmpty) return null;
      final first = marks.first;
      return FumbleLocation(
        latitude: first.latitude,
        longitude: first.longitude,
      );
    } catch (_) {
      return null;
    }
  }

  /// Reverse-geocodes coordinates to a street/city label. Null when offline
  /// or the platform geocoder has no result.
  static Future<String?> placeLabel(FumbleLocation location) async {
    try {
      final marks = await Geocoding().placemarkFromCoordinates(
        location.latitude,
        location.longitude,
      );
      if (marks.isEmpty) return null;
      return labelFromPlacemark(marks.first);
    } catch (_) {
      return null;
    }
  }

  /// Builds "street, city, region" from a platform placemark.
  static String? labelFromPlacemark(Placemark p) {
    final streetParts = [
      p.subThoroughfare?.trim(),
      p.thoroughfare?.trim(),
    ].whereType<String>().where((s) => s.isNotEmpty);
    var street = streetParts.join(' ');
    if (street.isEmpty) {
      final fallback = (p.street?.trim().isNotEmpty ?? false)
          ? p.street!.trim()
          : (p.name?.trim() ?? '');
      if (fallback.isNotEmpty &&
          fallback != p.locality?.trim() &&
          !RegExp(r'^-?\d+(\.\d+)?$').hasMatch(fallback)) {
        street = fallback;
      }
    }
    final city = (p.locality?.trim().isNotEmpty ?? false)
        ? p.locality!.trim()
        : (p.subAdministrativeArea?.trim() ?? '');
    final region = p.administrativeArea?.trim() ?? '';
    final country = p.country?.trim() ?? '';
    final label = [
      if (street.isNotEmpty) street,
      if (city.isNotEmpty) city,
      if (region.isNotEmpty && region != city) region,
      if (country.isNotEmpty && country != city && country != region) country,
    ].join(', ');
    return label.isEmpty ? null : label;
  }
}

