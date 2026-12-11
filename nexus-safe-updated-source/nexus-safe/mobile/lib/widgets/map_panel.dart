import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';

/// OpenStreetMap panel. No API key is needed for OSM tiles.
class MapPanel extends StatelessWidget {
  const MapPanel({
    super.key,
    this.current,
    this.destination,
    this.routes = const [],
    this.selectedRouteId,
    this.establishments = const [],
    this.height,
    this.markers = const [],
    this.zoom = 15,
  });

  final LatLng? current;
  final LatLng? destination;
  final List<RouteOption> routes;
  final String? selectedRouteId;
  final List<Establishment> establishments;
  final double? height;
  final List<Marker> markers;
  final double zoom;

  List<LatLng> get _points {
    final list = <LatLng>[
      if (current != null) current!,
      if (destination != null) destination!,
      for (final route in routes) ...route.geometry,
      for (final place in establishments) place.point,
    ];
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final points = _points;
    if (points.isEmpty) {
      return Container(
        height: height ?? 200,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20),
        ),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.map_outlined,
                color: Theme.of(context).colorScheme.outline, size: 32),
            const SizedBox(height: 6),
            Text(
              'Map appears after a GPS fix',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final selected = routes.isEmpty
        ? null
        : routes.firstWhere(
            (r) => r.id == selectedRouteId,
            orElse: () => routes.first,
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: height,
        child: FlutterMap(
          key: ValueKey(
            '${points.length}-${points.first.latitude.toStringAsFixed(3)}-${points.last.longitude.toStringAsFixed(3)}-${routes.length}-${selectedRouteId ?? ''}',
          ),
          options: MapOptions(
            initialCameraFit: CameraFit.bounds(
              bounds: LatLngBounds.fromPoints(points),
              padding: const EdgeInsets.all(36),
              maxZoom: 17,
            ),
            initialZoom: zoom,
            minZoom: 3,
            maxZoom: 19,
            backgroundColor: const Color(0xFFEDEFEC),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.nexussafe.app',
              maxZoom: 19,
            ),
            PolylineLayer(
              polylines: [
                for (final route in routes)
                  Polyline(
                    points: route.geometry,
                    strokeWidth: route.id == selected?.id ? 6 : 4,
                    color: route.id == selected?.id
                        ? scheme.primary
                        : scheme.outline.withValues(alpha: 0.55),
                  ),
              ],
            ),
            MarkerLayer(markers: [
              for (final place in establishments)
                Marker(
                  point: place.point,
                  width: 26,
                  height: 26,
                  child: Container(
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: scheme.primary, width: 2),
                    ),
                    child: Icon(
                      _iconFor(place.subcategory),
                      size: 14,
                      color: scheme.primary,
                    ),
                  ),
                ),
              if (current != null)
                Marker(
                  point: current!,
                  width: 22,
                  height: 22,
                  child: Container(
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 4),
                      ],
                    ),
                  ),
                ),
              if (destination != null)
                Marker(
                  point: destination!,
                  width: 34,
                  height: 34,
                  child: Icon(Icons.place, color: scheme.error, size: 34),
                ),
              ...markers,
            ]),
            RichAttributionWidget(
              alignment: AttributionAlignment.bottomLeft,
              attributions: [
                TextSourceAttribution(
                  'OpenStreetMap contributors',
                  onTap: () => launchUrl(
                    Uri.parse('https://www.openstreetmap.org/copyright'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconFor(String? subcategory) {
    switch (subcategory) {
      case 'pharmacy':
        return Icons.local_pharmacy_outlined;
      case 'cafe':
        return Icons.local_cafe_outlined;
      case 'restaurant':
      case 'fast_food':
        return Icons.restaurant_outlined;
      case 'bus_stop':
      case 'bus_station':
      case 'station':
        return Icons.directions_bus_outlined;
      case 'toilets':
        return Icons.wc;
      case 'police':
        return Icons.local_police_outlined;
      case 'hospital':
        return Icons.local_hospital_outlined;
      case 'bank':
      case 'atm':
        return Icons.account_balance_outlined;
      case 'supermarket':
      case 'convenience':
        return Icons.storefront_outlined;
      default:
        return Icons.circle_outlined;
    }
  }
}
