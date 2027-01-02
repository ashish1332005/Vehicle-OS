import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

enum GpsStatus {
  ok,
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
}

/// Resilient 3-tier GPS capture + Android Foreground Service live stream.
/// Tier 1: High accuracy (8s) -> Tier 2: Medium accuracy (6s) -> Tier 3: LastKnownPosition.
/// Foreground Stream keeps GPS alive even when the Driver locks the phone screen!
class LocationService {
  LocationService._();

  static StreamSubscription<Position>? _bgSub;
  static String? _activeStreamTimerId;

  static Future<GpsStatus> checkStatus({bool requestIfDenied = false}) async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return GpsStatus.serviceDisabled;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && requestIfDenied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        return GpsStatus.permissionDeniedForever;
      }
      if (permission == LocationPermission.denied) {
        return GpsStatus.permissionDenied;
      }
      return GpsStatus.ok;
    } catch (_) {
      return GpsStatus.serviceDisabled;
    }
  }

  static Future<GpsStatus> ensureEnabledOrOpenSettings() async {
    final current = await checkStatus(requestIfDenied: false);
    try {
      if (current == GpsStatus.serviceDisabled) {
        await Geolocator.openLocationSettings();
      } else if (current == GpsStatus.permissionDenied) {
        await Geolocator.requestPermission();
      } else if (current == GpsStatus.permissionDeniedForever) {
        await Geolocator.openAppSettings();
      }
    } catch (_) {}
    return checkStatus(requestIfDenied: false);
  }

  static Future<Map<String, double>?> getCurrentCoords({bool requestPermission = true}) async {
    final status = await checkStatus(requestIfDenied: requestPermission);
    if (status != GpsStatus.ok) return null;

    // Tier 1: High-accuracy GPS hardware fix (8s)
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      return {'lat': pos.latitude, 'lng': pos.longitude, 'accuracy': pos.accuracy};
    } catch (_) {}

    // Tier 2: Medium-accuracy network/GPS fallback (6s)
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 6),
        ),
      );
      return {'lat': pos.latitude, 'lng': pos.longitude, 'accuracy': pos.accuracy};
    } catch (_) {}

    // Tier 3: Last known cached position (accept any non-null fix indoors)
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) {
        return {'lat': last.latitude, 'lng': last.longitude, 'accuracy': last.accuracy};
      }
    } catch (_) {}

    return null;
  }

  /// Starts Android Foreground Location Stream so GPS keeps pinging even when phone is locked!
  static Future<void> startBackgroundTracking({
    required String timerId,
    required String vehicleName,
    required void Function(double lat, double lng) onPosition,
  }) async {
    if (_activeStreamTimerId == timerId && _bgSub != null) return;
    await stopBackgroundTracking();

    final status = await checkStatus(requestIfDenied: false);
    if (status != GpsStatus.ok) return;

    try {
      final LocationSettings settings = (!kIsWeb && Platform.isAndroid)
          ? AndroidSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              distanceFilter: 0,
              intervalDuration: const Duration(seconds: 10),
              forceLocationManager: false,
              foregroundNotificationConfig: ForegroundNotificationConfig(
                notificationTitle: 'Vehicle OS — $vehicleName',
                notificationText: 'काम चालू है • ड्यूटी एक्टिव',
                enableWakeLock: true,
                setOngoing: true,
              ),
            )
          : const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 5,
            );

      _activeStreamTimerId = timerId;
      _bgSub = Geolocator.getPositionStream(locationSettings: settings).listen(
        (Position pos) {
          onPosition(pos.latitude, pos.longitude);
        },
        onError: (_) {},
      );
    } catch (_) {
      _activeStreamTimerId = null;
    }
  }

  static Future<void> stopBackgroundTracking() async {
    _activeStreamTimerId = null;
    try {
      await _bgSub?.cancel();
    } catch (_) {}
    _bgSub = null;
  }
}
