import 'package:flutter/material.dart';

import '../models/models.dart';

class EstablishmentTile extends StatelessWidget {
  const EstablishmentTile({super.key, required this.place});

  final Establishment place;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final crowd = place.crowd;
    final crowdColor = switch (crowd.status) {
      'live' => const Color(0xFF2E7D32),
      'usual' => const Color(0xFF1565C0),
      'demo' => const Color(0xFF6A1B9A),
      _ => theme.colorScheme.outline,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: theme.colorScheme.secondaryContainer,
            child: Icon(
              place.subcategory == 'pharmacy'
                  ? Icons.local_pharmacy_outlined
                  : place.subcategory == 'bus_stop' ||
                          place.subcategory == 'bus_station'
                      ? Icons.directions_bus_outlined
                      : place.subcategory == 'cafe'
                          ? Icons.local_cafe_outlined
                          : place.subcategory == 'restaurant'
                              ? Icons.restaurant_outlined
                              : Icons.storefront_outlined,
              size: 18,
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place.displayName,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${place.category} · ${place.distanceFromRouteM.round()} m from route',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _tag(
                      context,
                      place.openingHours == null
                          ? 'Opening hours: not tagged'
                          : 'Hours: ${place.openingHours}',
                      theme.colorScheme.surfaceContainerHighest,
                      theme.colorScheme.onSurfaceVariant,
                    ),
                    _tag(
                      context,
                      'Crowd: ${crowd.label}',
                      crowdColor.withValues(alpha: 0.12),
                      crowdColor,
                    ),
                  ],
                ),
                if (crowd.note.isNotEmpty && crowd.status != 'unknown')
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      crowd.note,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(BuildContext context, String text, Color background, Color foreground) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: foreground, fontSize: 11),
      ),
    );
  }
}
