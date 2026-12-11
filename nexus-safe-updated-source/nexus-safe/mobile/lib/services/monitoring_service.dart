import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../config.dart';
import 'api_client.dart';

enum MonitorStatus { idle, running, error, stopped }

class MonitorMessage {
  MonitorMessage(this.time, this.text);
  final DateTime time;
  final String text;
}

/// Foreground-only journey monitoring.
///
/// The app polls the backend while it is active and reassesses route context.
/// This is not continuous emergency surveillance: nothing runs in the
/// background and no alert is sent to anyone.
class MonitoringService extends ChangeNotifier {
  MonitoringService(this._api);

  final ApiClient _api;
  Timer? _timer;

  MonitorStatus status = MonitorStatus.idle;
  String? errorMessage;
  List<LatLng> _route = const [];
  LatLng? _origin;
  List<String> _previousIds = [];
  double? _previousScore;
  DateTime? lastCheck;
  bool _checking = false;
  final List<MonitorMessage> messages = [];

  bool get isRunning => status == MonitorStatus.running;
  bool get hasRoute => _route.length >= 2;

  void attachRoute(List<LatLng> geometry) {
    _route = geometry;
    _previousIds = [];
    _previousScore = null;
  }

  Future<void> start(LatLng currentPosition, {List<LatLng>? route}) async {
    if (route != null && route.length >= 2) {
      _route = route;
    }
    if (!hasRoute) {
      errorMessage = 'Select a route before you start monitoring.';
      status = MonitorStatus.error;
      notifyListeners();
      return;
    }
    _origin = currentPosition;
    status = MonitorStatus.running;
    errorMessage = null;
    messages.clear();
    notifyListeners();
    await _check(currentPosition);
    _timer?.cancel();
    _timer = Timer.periodic(AppConfig.monitorInterval, (_) async {
      if (_checking) return;
      final point = await _latestPosition();
      if (point != null) await _check(point);
    });
  }

  void updatePosition(LatLng point) => _origin = point;

  Future<LatLng?> _latestPosition() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 12),
        ),
      );
      final point = LatLng(position.latitude, position.longitude);
      _origin = point;
      return point;
    } catch (_) {
      // Continue with the most recent user-authorized fix, but do not pretend
      // it is fresh. The user sees the reassessment/network status separately.
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) {
          final point = LatLng(last.latitude, last.longitude);
          _origin = point;
          return point;
        }
      } catch (_) {
        // Fall back to the latest fix supplied by the home screen.
      }
      return _origin;
    }
  }

  Future<void> _check(LatLng current) async {
    if (!hasRoute || _checking) return;
    _checking = true;
    try {
      final result = await _api.reassess(
        currentLocation: current,
        geometry: _route,
        previousEstablishmentIds: _previousIds,
        previousScore: _previousScore,
      );
      lastCheck = DateTime.now();
      _previousScore = result.score.score;
      _previousIds = result.establishmentIds;
      if (result.changes.isNotEmpty) {
        for (final change in result.changes) {
          messages.insert(0, MonitorMessage(DateTime.now(), change.message));
        }
      } else if (messages.isEmpty) {
        messages.add(
          MonitorMessage(
            DateTime.now(),
            'Context checked. No meaningful change detected.',
          ),
        );
      }
      errorMessage = null;
      status = MonitorStatus.running;
    } on ApiException catch (error) {
      errorMessage = error.message;
      status = MonitorStatus.error;
      messages.insert(
        0,
        MonitorMessage(DateTime.now(), 'Reassessment failed: ${error.message}'),
      );
    } catch (_) {
      errorMessage = 'Reassessment failed. Monitoring is still on.';
      status = MonitorStatus.error;
    } finally {
      _checking = false;
    }
    notifyListeners();
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    status = MonitorStatus.stopped;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
