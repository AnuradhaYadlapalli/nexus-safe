import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

enum LocationFailure { none, serviceDisabled, denied, deniedForever, unavailable }

class LocationResult {
  LocationResult({
    this.position,
    this.failure = LocationFailure.none,
    this.message = '',
  });

  final Position? position;
  final LocationFailure failure;
  final String message;

  LatLng? get point => position == null
      ? null
      : LatLng(position!.latitude, position!.longitude);

  bool get ok => position != null;
}

/// Wraps geolocator: permissions, GPS availability and a real position fix.
/// No hardcoded coordinates are ever returned.
class LocationService {
  Future<LocationResult> currentLocation() async {
    try {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return LocationResult(
        failure: LocationFailure.serviceDisabled,
        message: 'Location is off. Turn on GPS to see your position.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      return LocationResult(
        failure: LocationFailure.deniedForever,
        message:
            'Location permission is blocked. Open app settings and allow '
            'location to use the map and sharing.',
      );
    }
    if (permission == LocationPermission.denied) {
      return LocationResult(
        failure: LocationFailure.denied,
        message: 'Location permission was denied. Nexus Safe needs it for GPS.',
      );
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      return LocationResult(position: position);
    } catch (_) {
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) {
          return LocationResult(
            position: last,
            message: 'Using the last known position. GPS has no fix yet.',
          );
        }
      } catch (_) {
        // ignored, reported below
      }
      return LocationResult(
        failure: LocationFailure.unavailable,
        message: 'GPS has no fix. Move to an open area and try again.',
      );
    }
    } catch (_) {
      return LocationResult(
        failure: LocationFailure.unavailable,
        message: 'Location could not be accessed. Check GPS and app permissions.',
      );
    }
  }

  Future<bool> openSettings() => Geolocator.openAppSettings();
}
