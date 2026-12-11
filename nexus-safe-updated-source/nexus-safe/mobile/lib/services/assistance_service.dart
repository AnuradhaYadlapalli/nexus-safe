import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';

/// Dialler, maps and sharing helpers. These work without the backend.
class AssistanceService {
  Future<bool> callEmergency() => _open(Uri(scheme: 'tel', path: AppConfig.emergencyNumber));

  Future<bool> callNumber(String number) => _open(Uri(scheme: 'tel', path: number));

  Future<bool> openWalkingDirections(LatLng destination, {LatLng? origin}) {
    final query = StringBuffer(
      'https://www.google.com/maps/dir/?api=1&travelmode=walking'
      '&destination=${destination.latitude},${destination.longitude}',
    );
    if (origin != null) {
      query.write('&origin=${origin.latitude},${origin.longitude}');
    }
    return _open(Uri.parse(query.toString()));
  }

  String locationLink(LatLng point) =>
      'https://www.google.com/maps/search/?api=1&query=${point.latitude},${point.longitude}';

  /// Shares through the apps the phone offers. The app cannot confirm delivery.
  Future<bool> shareLocation({
    required LatLng point,
    String? note,
  }) async {
    final link = locationLink(point);
    final intro = note ?? 'My current location from Nexus Safe';
    final text =
        '$intro\n$link\nCoordinates: ${point.latitude.toStringAsFixed(5)}, '
        '${point.longitude.toStringAsFixed(5)}';
    try {
      final result = await Share.share(text, subject: 'My current location');
      return result.status != ShareResultStatus.unavailable;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      try {
        return await launchUrl(uri);
      } catch (_) {
        return false;
      }
    }
  }
}
