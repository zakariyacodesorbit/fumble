import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:fumble/core/config/app_config.dart';
import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/services/location/fumble_location_service.dart';
import 'package:fumble/services/location/location_reading.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/widgets/buttons/primary_button.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';

/// Shared meeting-place picker for Full Fumble, Half Fumble, and scan preview.
///
/// The pin stays in the center. Dragging the map chooses the place. GPS updates
/// the camera only until the person moves the map themselves.
class FumbleLocationPicker {
  FumbleLocationPicker._();

  static Future<ConfirmedFumblePlace?> show(
    BuildContext context, {
    FumbleLocation? initial,
  }) {
    return Navigator.of(context).push<ConfirmedFumblePlace>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _FumbleLocationPickerPage(initial: initial),
      ),
    );
  }
}

class _FumbleLocationPickerPage extends StatefulWidget {
  const _FumbleLocationPickerPage({this.initial});

  final FumbleLocation? initial;

  @override
  State<_FumbleLocationPickerPage> createState() =>
      _FumbleLocationPickerPageState();
}

class _FumbleLocationPickerPageState extends State<_FumbleLocationPickerPage> {
  final MapController _mapController = MapController();
  StreamSubscription<LocationReading>? _fixes;
  Timer? _timeout;

  LocationReading? _gps;
  bool _followGps = true;
  bool _locating = true;
  bool _approximate = false;
  bool _timedOut = false;
  bool _servicesOff = false;
  bool _permissionDenied = false;
  bool _confirming = false;
  bool _mapReady = false;
  LatLng? _center;

  @override
  void initState() {
    super.initState();
    final start = widget.initial;
    if (start != null) {
      _center = LatLng(start.latitude, start.longitude);
      // Keep a saved pin put. GPS may still draw the accuracy circle.
      _followGps = false;
      _locating = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_start());
    });
  }

  @override
  void dispose() {
    _timeout?.cancel();
    unawaited(_fixes?.cancel());
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _start({bool follow = false}) async {
    _timeout?.cancel();
    await _fixes?.cancel();
    if (!mounted) return;
    setState(() {
      _locating = true;
      _timedOut = false;
      _servicesOff = false;
      _permissionDenied = false;
      if (follow) _followGps = true;
    });

    final allowed = await FumbleLocationService.ensurePermission(context);
    if (!mounted) return;
    if (!allowed) {
      setState(() {
        _locating = false;
        _permissionDenied = true;
      });
      return;
    }
    final servicesOn = await FumbleLocationService.ensureLocationServices(
      context,
    );
    if (!mounted) return;
    if (!servicesOn) {
      setState(() {
        _locating = false;
        _servicesOff = true;
      });
      return;
    }

    _approximate = await FumbleLocationService.requestPreciseIfNeeded();
    if (!mounted) return;

    _timeout = Timer(const Duration(seconds: 20), () {
      if (!mounted || !_locating) return;
      setState(() {
        _locating = false;
        _timedOut = _gps == null ||
            LocationReadingJudge.judge(_gps!) !=
                LocationReadingQuality.acceptable;
      });
    });

    _fixes = FumbleLocationService.watchFixes().listen(
      _onFix,
      onError: (Object _) {
        if (!mounted) return;
        setState(() {
          _locating = false;
          _timedOut = true;
        });
      },
    );
  }

  void _onFix(LocationReading reading) {
    if (!mounted) return;
    final quality = LocationReadingJudge.judge(reading);
    final point = LatLng(reading.latitude, reading.longitude);
    final acceptable = quality == LocationReadingQuality.acceptable;
    setState(() {
      _gps = reading;
      _center ??= point;
      if (acceptable) {
        _locating = false;
        _timedOut = false;
      }
    });
    if (_followGps && _mapReady) {
      _mapController.move(point, _mapController.camera.zoom);
    } else if (_followGps && _center == point) {
      // Map is about to open on this point.
    }
  }

  void _useCurrentLocation() {
    final gps = _gps;
    setState(() => _followGps = true);
    if (gps != null && _mapReady) {
      final point = LatLng(gps.latitude, gps.longitude);
      _mapController.move(point, 17);
    } else {
      unawaited(_start(follow: true));
    }
  }

  Future<void> _confirm() async {
    final center = _mapReady
        ? _mapController.camera.center
        : _center;
    if (center == null || _confirming) return;
    setState(() => _confirming = true);
    final location = FumbleLocation(
      latitude: center.latitude,
      longitude: center.longitude,
    );
    // The address describes the pin. It never chooses the coordinates.
    final address = await FumbleLocationService.placeLabel(location);
    if (!mounted) return;
    Navigator.of(context).pop(
      ConfirmedFumblePlace(
        location: location,
        address: address,
      ),
    );
  }

  String get _status {
    if (_permissionDenied) return AppConstant.locationPermissionShort;
    if (_servicesOff) return AppConstant.locationServicesOffShort;
    if (_approximate && _locating) return AppConstant.locationApproximate;
    if (_locating) return AppConstant.locationFindingPrecise;
    final gps = _gps;
    if (gps != null &&
        LocationReadingJudge.judge(gps) == LocationReadingQuality.acceptable &&
        _followGps) {
      return AppConstant.locationPreciseReady;
    }
    if (_approximate) return AppConstant.locationApproximate;
    if (_timedOut && (gps == null ||
        LocationReadingJudge.judge(gps) != LocationReadingQuality.acceptable)) {
      return AppConstant.locationPoorAccuracy;
    }
    return AppConstant.locationMovePin;
  }

  @override
  Widget build(BuildContext context) {
    final center = _center;
    final gps = _gps;
    final gpsPoint = gps == null
        ? null
        : LatLng(gps.latitude, gps.longitude);
    final accuracy = gps == null || gps.accuracyMeters <= 0
        ? null
        : gps.accuracyMeters;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        title: AppConstant.locationPickerTitle.toText(
          fontSize: 18,
          fontWeight: AppStyle.w700,
          color: AppColors.textPrimary,
        ),
      ),
      body: Column(
        children: [
          Material(
            color: AppColors.surfaceElevated,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  if (_locating)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(
                      Icons.my_location,
                      size: 16,
                      color: AppColors.primaryMuted,
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _status.toText(
                      fontSize: 13,
                      fontWeight: AppStyle.w500,
                      color: AppColors.textSecondary,
                      maxLine: 3,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: center == null
                ? Center(
                    child: _locating
                        ? const CircularProgressIndicator()
                        : Padding(
                            padding: const EdgeInsets.all(24),
                            child: _status.toText(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                              textAlign: TextAlign.center,
                            ),
                          ),
                  )
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: center,
                      initialZoom: 17,
                      onMapReady: () {
                        _mapReady = true;
                        final gps = _gps;
                        if (_followGps && gps != null) {
                          _mapController.move(
                            LatLng(gps.latitude, gps.longitude),
                            17,
                          );
                        }
                      },
                      onPositionChanged: (camera, hasGesture) {
                        if (hasGesture && _followGps) {
                          setState(() => _followGps = false);
                        }
                      },
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.drag |
                            InteractiveFlag.pinchZoom |
                            InteractiveFlag.doubleTapZoom |
                            InteractiveFlag.flingAnimation,
                      ),
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: AppConfig.androidApplicationId,
                      ),
                      if (gpsPoint != null && accuracy != null)
                        CircleLayer(
                          circles: [
                            CircleMarker(
                              point: gpsPoint,
                              radius: accuracy,
                              useRadiusInMeter: true,
                              color: const Color(0x332196F3),
                              borderColor: const Color(0xFF2196F3),
                              borderStrokeWidth: 1.5,
                            ),
                          ],
                        ),
                      if (gpsPoint != null)
                        CircleLayer(
                          circles: [
                            CircleMarker(
                              point: gpsPoint,
                              radius: 7,
                              color: const Color(0xFF2196F3),
                              borderColor: Colors.white,
                              borderStrokeWidth: 2,
                            ),
                          ],
                        ),
                    ],
                  ),
                      ),
                      const IgnorePointer(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: 36),
                          child: Icon(
                            Icons.location_on,
                            color: Color(0xFFE53935),
                            size: 42,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PrimaryButton(
                buttonName: AppConstant.locationConfirm,
                isLoading: _confirming,
                onPressed: center == null ? null : _confirm,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: PrimaryButton(
                      buttonName: AppConstant.locationRetry,
                      filled: false,
                      textSize: 13,
                      onPressed: _confirming ? null : () => _start(follow: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PrimaryButton(
                      buttonName: AppConstant.locationUseCurrent,
                      filled: false,
                      textSize: 13,
                      onPressed: _confirming ? null : _useCurrentLocation,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
