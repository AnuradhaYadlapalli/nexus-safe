import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../models/models.dart';
import '../screens/fake_call_screen.dart';
import '../screens/routes_screen.dart';
import '../services/api_client.dart';
import '../services/location_service.dart';
import '../services/monitoring_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/emergency_bar.dart';
import '../widgets/map_panel.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _destinationController = TextEditingController();
  final FocusNode _destinationFocus = FocusNode();

  LatLng? _current;
  Position? _position;
  bool _locating = false;
  String? _locationError;
  bool _permissionBlocked = false;

  List<GeoPlace> _suggestions = const [];
  GeoPlace? _destination;
  bool _searching = false;
  String? _searchError;
  Timer? _debounce;

  bool _findingRoutes = false;
  String? _routesError;
  RouteOption? _activeRoute;

  bool _listening = false;
  Timer? _listenWatchdog;
  bool _backendOk = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshLocation());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _listenWatchdog?.cancel();
    _destinationController.dispose();
    _destinationFocus.dispose();
    super.dispose();
  }

  Future<void> _refreshLocation() async {
    final scope = AppScope.of(context);
    setState(() {
      _locating = true;
      _locationError = null;
    });
    final result = await scope.location.currentLocation();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _position = result.position;
      if (result.ok && result.point != null) {
        _current = result.point;
        _locationError = result.message.isEmpty ? null : result.message;
        _permissionBlocked = false;
      } else {
        _locationError = result.message;
        _permissionBlocked = result.failure == LocationFailure.deniedForever ||
            result.failure == LocationFailure.denied;
      }
    });
    if (result.ok && result.point != null) {
      scope.monitoring.updatePosition(result.point!);
    }
    _checkBackend();
  }

  Future<void> _checkBackend() async {
    final scope = AppScope.of(context);
    final ok = await scope.api.health();
    if (mounted) setState(() => _backendOk = ok);
  }

  void _onDestinationChanged(String value) {
    _debounce?.cancel();
    setState(() {
      _destination = null;
      _searchError = null;
    });
    final query = value.trim();
    if (query.length < 3) {
      setState(() => _suggestions = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 650), () => _search(query));
  }

  Future<void> _search(String query) async {
    final scope = AppScope.of(context);
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final results = await scope.api.geocode(query);
      if (!mounted) return;
      setState(() {
        _suggestions = results;
        _searching = false;
        if (results.isEmpty) {
          _searchError = 'No place found. Add a city or try another name.';
        }
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _suggestions = const [];
        _searchError = error.message;
      });
    }
  }

  void _selectDestination(GeoPlace place) {
    setState(() {
      _destination = place;
      _destinationController.text = place.displayName;
      _suggestions = const [];
      _searchError = null;
    });
    _destinationFocus.unfocus();
  }

  Future<void> _findRoutes() async {
    final scope = AppScope.of(context);
    if (_locating || _findingRoutes) return;

    if (_current == null) {
      await _refreshLocation();
      if (_current == null) {
        _snack('Your current location is needed. Turn on GPS and try again.');
        return;
      }
    }

    var destination = _destination;
    if (destination == null) {
      final text = _destinationController.text.trim();
      if (text.length < 3) {
        _snack('Enter a destination first.');
        return;
      }
      setState(() => _searching = true);
      try {
        final results = await scope.api.geocode(text);
        if (!mounted) return;
        setState(() => _searching = false);
        if (results.isEmpty) {
          _snack('That destination was not found.');
          return;
        }
        destination = results.first;
        if (mounted) _selectDestination(destination);
      } on ApiException catch (error) {
        if (!mounted) return;
        setState(() => _searching = false);
        _snack(error.message);
        return;
      }
    }

    setState(() {
      _findingRoutes = true;
      _routesError = null;
    });
    try {
      final plan = await scope.api.findRoutes(_current!, destination.point);
      if (!mounted) return;
      setState(() => _findingRoutes = false);
      final chosen = await Navigator.of(context).push<RouteOption>(
        MaterialPageRoute(
          builder: (_) => RoutesScreen(
            plan: plan,
            origin: _current!,
            destination: destination!.point,
            destinationLabel: destination.displayName,
          ),
        ),
      );
      if (!mounted) return;
      if (chosen != null) {
        setState(() => _activeRoute = chosen);
        scope.monitoring.attachRoute(chosen.geometry);
        _snack('Route selected. You can start journey monitoring.');
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _findingRoutes = false;
        _routesError = error.message;
      });
    }
  }

  Future<void> _toggleMonitoring(bool value) async {
    final scope = AppScope.of(context);
    if (!value) {
      await scope.monitoring.stop();
      return;
    }
    if (_current == null) {
      await _refreshLocation();
      if (_current == null) {
        _snack('Journey monitoring needs your current location.');
        return;
      }
    }
    if (_activeRoute == null) {
      _snack('Find routes and select one before starting monitoring.');
      return;
    }
    await scope.monitoring.start(_current!, route: _activeRoute!.geometry);
  }

  Future<void> _startVoice() async {
    final scope = AppScope.of(context);
    if (_listening) {
      await scope.voice.stop();
      setState(() => _listening = false);
      return;
    }
    setState(() => _listening = true);
    final words = await scope.voice.listen(onKeyword: _openAssistance);
    if (!mounted) return;
    // Watchdog: reset the button when recognition ends on its own.
    _listenWatchdog?.cancel();
    _listenWatchdog = Timer(const Duration(seconds: 14), () {
      if (mounted) setState(() => _listening = false);
    });
    if (scope.voice.errorMessage != null) {
      setState(() => _listening = false);
      _snack(scope.voice.errorMessage!);
      return;
    }
    setState(() {});
    if (words.isEmpty) {
      _snack(
        'Listening stopped. Say "${AppConfig.assistanceKeyword}" or use the '
        'emergency button.',
      );
    } else {
      _snack('Heard: "$words". Keyword not recognised.');
      setState(() => _listening = false);
    }
  }

  void _openAssistance() {
    if (!mounted) return;
    setState(() => _listening = false);
    final scope = AppScope.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                children: [
                  const Icon(Icons.campaign_outlined),
                  const SizedBox(width: 8),
                  Text('Assistance options',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.call, color: AppTheme.emergency),
              title: const Text('Call 112'),
              onTap: () async {
                Navigator.of(context).pop();
                await scope.assistance.callEmergency();
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_location_outlined),
              title: const Text('Share my location'),
              onTap: () async {
                Navigator.of(context).pop();
                await shareCurrentLocation(context, _current, scope.assistance);
              },
            ),
            ListTile(
              leading: const Icon(Icons.theater_comedy_outlined),
              title: const Text('Start simulated call'),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const FakeCallScreen()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.route_outlined),
              title: Text(
                scope.monitoring.isRunning ? 'Stop journey monitoring' : 'Start journey monitoring',
              ),
              onTap: () {
                Navigator.of(context).pop();
                _toggleMonitoring(!scope.monitoring.isRunning);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openBackendSettings() async {
    final scope = AppScope.of(context);
    final controller = TextEditingController(text: scope.api.baseUrl);
    String? status;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Backend'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Address of the Nexus Safe API. The app sends no API keys. '
                'Emergency features work without it.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'Base URL'),
              ),
              if (status != null) ...[
                const SizedBox(height: 10),
                Text(status!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final previousUrl = scope.api.baseUrl;
                scope.api.baseUrl = controller.text.trim();
                final reachable = await scope.api.health();
                scope.api.baseUrl = previousUrl;
                if (!context.mounted) return;
                setDialogState(() => status = reachable
                    ? 'Server reachable at the entered address.'
                    : 'Server not reachable at the entered address.');
              },
              child: const Text('Test'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final value = controller.text.trim();
                if (!value.startsWith('http://') && !value.startsWith('https://')) {
                  setDialogState(() => status = 'Use a full http:// or https:// address.');
                  return;
                }
                await scope.settings.saveBaseUrl(value);
                scope.api.baseUrl = value;
                if (context.mounted) Navigator.of(context).pop();
                _checkBackend();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(Icons.shield_outlined, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 10),
            const Text('Nexus Safe'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Backend settings',
            onPressed: _openBackendSettings,
            icon: Icon(
              Icons.hub_outlined,
              color: _backendOk ? theme.colorScheme.primary : theme.colorScheme.outline,
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshLocation,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text(
              'Walk with context, not guarantees.',
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700, height: 1.2),
            ),
            const SizedBox(height: 4),
            Text(
              'See walking alternatives, mapped public places and available '
              'crowd information before you go.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            MapPanel(
              current: _current,
              destination: _destination?.point,
              height: 200,
            ),
            const SizedBox(height: 16),
            SectionCard(
              title: 'Your location',
              trailing: IconButton(
                tooltip: 'Refresh location',
                onPressed: _locating ? null : _refreshLocation,
                icon: _locating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location, size: 20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_current != null)
                    Row(
                      children: [
                        Icon(Icons.gps_fixed,
                            size: 18, color: theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${_current!.latitude.toStringAsFixed(5)}, '
                            '${_current!.longitude.toStringAsFixed(5)}'
                            '${_position != null ? ' · ±${_position!.accuracy.round()} m' : ''}',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    )
                  else if (_locating)
                    const LinearProgressIndicator(minHeight: 3)
                  else
                    const EmptyState(
                      icon: Icons.location_off_outlined,
                      title: 'No position yet',
                      message: 'Nexus Safe needs GPS to show your position.',
                    ),
                  if (_locationError != null) ...[
                    const SizedBox(height: 10),
                    InfoBanner(
                      icon: Icons.warning_amber_rounded,
                      message: _locationError!,
                      action: _permissionBlocked
                          ? TextButton(
                              onPressed: () => scope.location.openSettings(),
                              child: const Text('Settings'),
                            )
                          : null,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Destination',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _destinationController,
                    focusNode: _destinationFocus,
                    textInputAction: TextInputAction.search,
                    onChanged: _onDestinationChanged,
                    onSubmitted: (_) => _findRoutes(),
                    decoration: InputDecoration(
                      hintText: 'Address, place or landmark',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searching
                          ? const Padding(
                              padding: EdgeInsets.all(14),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : _destinationController.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Clear',
                                  icon: const Icon(Icons.close),
                                  onPressed: () {
                                    _destinationController.clear();
                                    setState(() {
                                      _destination = null;
                                      _suggestions = const [];
                                      _searchError = null;
                                    });
                                  },
                                )
                              : null,
                    ),
                  ),
                  if (_suggestions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        border:
                            Border.all(color: theme.colorScheme.outlineVariant),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          for (final place in _suggestions.take(4))
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.place_outlined, size: 18),
                              title: Text(
                                place.displayName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                              onTap: () => _selectDestination(place),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (_searchError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _searchError!,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _findingRoutes ? null : _findRoutes,
                    icon: _findingRoutes
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.route_outlined),
                    label: Text(_findingRoutes ? 'Finding routes…' : 'Find routes'),
                  ),
                  if (_routesError != null) ...[
                    const SizedBox(height: 10),
                    InfoBanner(
                      icon: Icons.cloud_off_outlined,
                      color: theme.colorScheme.errorContainer,
                      message: _routesError!,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Journey monitoring',
              child: ListenableBuilder(
                listenable: scope.monitoring,
                builder: (context, _) {
                  final monitoring = scope.monitoring;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  monitoring.isRunning
                                      ? 'Monitoring on'
                                      : monitoring.status == MonitorStatus.error
                                          ? 'Monitoring problem'
                                          : 'Monitoring off',
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _activeRoute == null
                                      ? 'Select a route first.'
                                      : '${_activeRoute!.distanceLabel} · '
                                          '${_activeRoute!.durationLabel} selected route',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: monitoring.isRunning,
                            onChanged: _toggleMonitoring,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Checks route context every '
                        '${AppConfig.monitorInterval.inSeconds} s while this app is '
                        'open. This is not continuous surveillance and no alert is '
                        'sent to anyone.',
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                      if (monitoring.errorMessage != null) ...[
                        const SizedBox(height: 8),
                        InfoBanner(
                          icon: Icons.sync_problem,
                          color: theme.colorScheme.errorContainer,
                          message: monitoring.errorMessage!,
                        ),
                      ],
                      if (monitoring.messages.isNotEmpty) ...[
                        const Divider(height: 24),
                        for (final message in monitoring.messages.take(3))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.notifications_none,
                                    size: 16, color: theme.colorScheme.primary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(message.text,
                                      style: theme.textTheme.bodySmall),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Quick assistance',
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => const FakeCallScreen()),
                          ),
                          icon: const Icon(Icons.phone_in_talk_outlined, size: 18),
                          label: const Text('Fake call'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _startVoice,
                          icon: Icon(
                            _listening ? Icons.mic : Icons.mic_none,
                            size: 18,
                          ),
                          label: Text(_listening ? 'Listening…' : 'Voice help'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Voice help listens only while you press it, for '
                    '"${AppConfig.assistanceKeyword}". Recognition depends on '
                    'your device and is not guaranteed.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const InfoBanner(
              icon: Icons.info_outline,
              message:
                  'Scores are indicative context from OpenStreetMap: mapped '
                  'places, tagged hours and data coverage. They are not safety '
                  'probabilities. Missing data is shown as Unknown and never '
                  'treated as safe or unsafe.',
            ),
          ],
        ),
      ),
      bottomNavigationBar: EmergencyBar(
        currentLocation: _current,
        onShareWithoutLocation: _refreshLocation,
      ),
    );
  }
}
