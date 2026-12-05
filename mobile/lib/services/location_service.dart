import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

/// GPS capture + reverse geocoding (address lookup).
class LocationService {
  LocationService._();

  /// Ensure permissions are granted; throws a friendly message if not.
  static Future<void> ensurePermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationException(
        'Location services are disabled. Please enable GPS in your device settings.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const LocationException(
        'Location permission denied. Allow location access to report a problem.',
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationException(
        'Location permission is permanently denied. Enable it in app settings.',
      );
    }
  }

  /// Capture current GPS position (requests permission first).
  static Future<Position> current() async {
    await ensurePermission();
    return Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
      timeLimit: const Duration(seconds: 20),
    );
  }

  /// Reverse geocode coordinates into a readable address.
  static Future<String> addressOf(double lat, double lng) async {
    try {
      final placemarks = await placemarkFromCoordinates(lat, lng);
      if (placemarks.isEmpty) return '';
      final p = placemarks.first;
      final bits = [
        p.street,
        p.subLocality,
        p.locality,
        p.administrativeArea,
      ].where((b) => b != null && b.isNotEmpty).toList();
      return bits.take(4).join(', ');
    } catch (_) {
      return '';
    }
  }
}

class LocationException implements Exception {
  const LocationException(this.message);
  final String message;

  @override
  String toString() => message;
}
