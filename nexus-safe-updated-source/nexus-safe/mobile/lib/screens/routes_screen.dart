import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../models/models.dart';
import '../services/api_client.dart';
import '../widgets/common.dart';
import '../widgets/emergency_bar.dart';
import '../widgets/establishment_tile.dart';
import '../widgets/map_panel.dart';
import '../widgets/score_details.dart';

class RoutesScreen extends StatefulWidget {
  const RoutesScreen({
    super.key,
    required this.plan,
    required this.origin,
    required this.destination,
    required this.destinationLabel,
  });

  final RoutePlan plan;
  final LatLng origin;
  final LatLng destination;
  final String destinationLabel;

  @override
  State<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends State<RoutesScreen> {
  String? _selectedId;
  RouteContext? _context;
  bool _loadingContext = false;
  String? _contextError;
  String? _openingError;

  @override
  void initState() {
    super.initState();
    if (widget.plan.routes.isNotEmpty) {
      _selectedId = widget.plan.routes.first.id;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _loadContext(_selectedId!));
    }
  }

  RouteOption? get _selected {
    if (widget.plan.routes.isEmpty) return null;
    return widget.plan.routes.firstWhere(
      (route) => route.id == _selectedId,
      orElse: () => widget.plan.routes.first,
    );
  }

  Future<void> _loadContext(String routeId) async {
    final scope = AppScope.of(context);
    final route = widget.plan.routes.firstWhere((r) => r.id == routeId);
    setState(() {
      _loadingContext = true;
      _contextError = null;
      _context = null;
    });
    try {
      final context = await scope.api.context(route.geometry);
      if (!mounted || _selectedId != routeId) return;
      setState(() {
        _context = context;
        _loadingContext = false;
      });
    } on ApiException catch (error) {
      if (!mounted || _selectedId != routeId) return;
      setState(() {
        _loadingContext = false;
        _contextError = error.message;
      });
    }
  }

  void _select(RouteOption route) {
    if (_selectedId == route.id) return;
    setState(() => _selectedId = route.id);
    _loadContext(route.id);
  }

  Future<void> _openDirections() async {
    final scope = AppScope.of(context);
    final route = _selected;
    if (route == null) return;
    final ok = await scope.assistance
        .openWalkingDirections(widget.destination, origin: widget.origin);
    if (!mounted) return;
    if (!ok) {
      setState(() => _openingError =
          'Google Maps could not be opened. Install a maps app or open the link manually.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final routes = widget.plan.routes;
    final selected = _selected;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Walking routes'),
        leading: BackButton(onPressed: () => Navigator.of(context).pop(selected)),
      ),
      body: routes.isEmpty
          ? const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: const [
                EmptyState(
                  icon: Icons.route_outlined,
                  title: 'No routes returned',
                  message:
                      'The routing service returned no walking route for these points.',
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Text(
                  'To: ${widget.destinationLabel}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                MapPanel(
                  current: widget.origin,
                  destination: widget.destination,
                  routes: routes,
                  selectedRouteId: _selectedId,
                  establishments: _context?.establishments ?? const [],
                  height: 260,
                ),
                const SizedBox(height: 6),
                Text(
                  'Alternatives from ${widget.plan.provider}. Tap a route to select it.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                if (widget.plan.contextError != null) ...[
                  const SizedBox(height: 10),
                  InfoBanner(
                    icon: Icons.cloud_off_outlined,
                    color: theme.colorScheme.errorContainer,
                    message:
                        'Context unavailable: ${widget.plan.contextError}. Routes '
                        'are still shown; no score is invented.',
                  ),
                ],
                const SizedBox(height: 12),
                for (final route in routes) ...[
                  _RouteCard(
                    route: route,
                    index: routes.indexOf(route) + 1,
                    selected: route.id == _selectedId,
                    onTap: () => _select(route),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => Navigator.of(context).pop(selected),
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('Use this route'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _openDirections,
                        icon: const Icon(Icons.map_outlined, size: 18),
                        label: const Text('Google Maps'),
                      ),
                    ),
                  ],
                ),
                if (_openingError != null) ...[
                  const SizedBox(height: 8),
                  Text(_openingError!,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.error)),
                ],
                const SizedBox(height: 16),
                SectionCard(
                  title: 'Context for the selected route',
                  child: _loadingContext
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : _contextError != null
                          ? InfoBanner(
                              icon: Icons.cloud_off_outlined,
                              color: theme.colorScheme.errorContainer,
                              message:
                                  'Nearby data is unavailable: $_contextError '
                                  'No score is shown without data.',
                            )
                          : _context == null
                              ? const EmptyState(
                                  icon: Icons.travel_explore,
                                  title: 'No context loaded',
                                  message: 'Select a route to load nearby places.',
                                )
                              : ScoreDetails(score: _context!.score),
                ),
                if (_context != null) ...[
                  const SizedBox(height: 12),
                  SectionCard(
                    title: 'Nearby public places',
                    trailing: Text(
                      '${_context!.establishments.length}',
                      style: theme.textTheme.labelLarge,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Within ${_context!.radiusM} m of the route, from '
                          'OpenStreetMap. Distances are straight line, not walking '
                          'distance.',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                        const Divider(height: 20),
                        if (_context!.establishments.isEmpty)
                          const EmptyState(
                            icon: Icons.storefront_outlined,
                            title: 'No mapped establishments',
                            message:
                                'OpenStreetMap has no public places mapped in this '
                                'corridor. This is missing data, not a safety finding.',
                          )
                        else
                          for (final place in _context!.establishments.take(25))
                            EstablishmentTile(place: place),
                        if (_context!.establishments.length > 25)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              '+ ${_context!.establishments.length - 25} more places '
                              'mapped along this route.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        if (_context!.truncated)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              'The list is limited to keep the app fast.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        if (_context!.sources.isNotEmpty) ...[
                          const Divider(height: 20),
                          Text(
                            'Sources: ${_context!.sources.join(' · ')}',
                            style: theme.textTheme.labelSmall
                                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Nexus Safe never claims that a route or place is safe. '
                  'Indicative scores describe mapped context and data coverage.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
      bottomNavigationBar: EmergencyBar(currentLocation: widget.origin),
    );
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.route,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final RouteOption route;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: selected ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: selected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.surfaceContainerHighest,
                child: Text(
                  '$index',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: selected
                        ? theme.colorScheme.onPrimary
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selected ? 'Selected route' : 'Alternative $index',
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${route.distanceLabel} · ${route.durationLabel} walking',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              ScorePill(score: route.score, label: 'context'),
            ],
          ),
        ),
      ),
    );
  }
}
