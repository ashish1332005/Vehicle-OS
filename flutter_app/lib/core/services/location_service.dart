import 'package:geolocator/geolocator.dart';

/// Captures high-accuracy GPS coordinates on Driver START / STOP / Live Pings.
/// Uses GPS hardware (LocationAccuracy.high) instead of coarse cell-tower location.
class LocationService {
  LocationService._();

  static Future<Map<String, double>?> getCurrentCoords() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return null;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) return null;
      }
      if (permission == LocationPermission.deniedForever) return null;

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );

      // Ignore wildly inaccurate (> 500m) network fixes if possible
      if (pos.accuracy > 500) {
        final retry = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.best,
            timeLimit: Duration(seconds: 8),
          ),
        );
        return {'lat': retry.latitude, 'lng': retry.longitude, 'accuracy': retry.accuracy};
      }

      return {'lat': pos.latitude, 'lng': pos.longitude, 'accuracy': pos.accuracy};
    } catch (_) {
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null && last.accuracy <= 200) {
          return {'lat': last.latitude, 'lng': last.longitude, 'accuracy': last.accuracy};
        }
      } catch (_) {}
      return null;
    }
  }
}
