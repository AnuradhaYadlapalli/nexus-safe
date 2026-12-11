import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../services/assistance_service.dart';
import '../theme.dart';
import 'common.dart';

/// Emergency controls that stay available even when the backend is offline.
class EmergencyBar extends StatelessWidget {
  const EmergencyBar({
    super.key,
    required this.currentLocation,
    this.onShareWithoutLocation,
  });

  final LatLng? currentLocation;
  final VoidCallback? onShareWithoutLocation;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.emergency,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: () async {
                    final ok = await scope.assistance.callEmergency();
                    if (!context.mounted) return;
                    if (!ok) {
                      _snack(context, 'Could not open the dialler. Dial 112 manually.');
                    }
                  },
                  icon: const Icon(Icons.call),
                  label: const Text('Emergency · 112'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () async {
                    final point = currentLocation;
                    if (point == null) {
                      _snack(context, 'No GPS position yet. Your location could not be shared.');
                      onShareWithoutLocation?.call();
                      return;
                    }
                    final ok = await scope.assistance.shareLocation(point: point);
                    if (!context.mounted) return;
                    if (!ok) {
                      _snack(context, 'Sharing is unavailable on this device.');
                    }
                  },
                  icon: const Icon(Icons.share_location_outlined, size: 18),
                  label: const Text('Share'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Opens the system share sheet with a Google Maps link from real coordinates.
Future<bool> shareCurrentLocation(
  BuildContext context,
  LatLng? point,
  AssistanceService assistance,
) async {
  if (point == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No current location. Wait for a GPS fix.')),
    );
    return false;
  }
  return assistance.shareLocation(point: point);
}
