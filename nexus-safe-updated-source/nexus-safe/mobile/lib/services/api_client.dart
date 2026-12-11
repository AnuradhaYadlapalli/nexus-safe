import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../models/models.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// REST client for the Nexus Safe backend. No API keys live in this app.
class ApiClient {
  ApiClient({http.Client? client, String? baseUrl})
      : _client = client ?? http.Client(),
        baseUrl = baseUrl ?? AppConfig.defaultBaseUrl;

  final http.Client _client;
  String baseUrl;
  // The public Overpass service can queue an OpenStreetMap request for
  // 30 s or more, so route and context calls need a generous timeout.
  Duration timeout = const Duration(seconds: 75);

  Uri _uri(String path, [Map<String, String>? query]) {
    var root = baseUrl.trim();
    if (root.endsWith('/')) root = root.substring(0, root.length - 1);
    return Uri.parse('$root$path').replace(queryParameters: query);
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    try {
      final uri = _uri(path, query);
      final headers = <String, String>{'Accept': 'application/json'};
      http.Response response;
      if (method == 'GET') {
        response = await _client.get(uri, headers: headers).timeout(timeout);
      } else {
        headers['Content-Type'] = 'application/json';
        response = await _client
            .post(uri, headers: headers, body: jsonEncode(body))
            .timeout(timeout);
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      throw ApiException(_messageFor(response), statusCode: response.statusCode);
    } on TimeoutException {
      throw ApiException('The server took too long to answer. Try again.');
    } on SocketException {
      throw ApiException(
        'Cannot reach the Nexus Safe server. Check your connection and the '
        'backend URL. Emergency features still work offline.',
      );
    } on FormatException {
      throw ApiException('The server sent a response the app cannot read.');
    }
  }

  String _messageFor(http.Response response) {
    try {
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) {
        final detail = data['detail'];
        if (detail is String) return detail;
        if (detail is List && detail.isNotEmpty) {
          return 'The request was rejected. Check the entered values.';
        }
      }
    } catch (_) {
      // fall through
    }
    if (response.statusCode == 502 || response.statusCode == 503) {
      return 'A map data service is unavailable right now. Try again later.';
    }
    return 'The server returned error ${response.statusCode}.';
  }

  Future<bool> health() async {
    try {
      await _request('GET', '/api/v1/health');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<GeoPlace>> geocode(String query) async {
    final data =
        await _request('GET', '/api/v1/geocode', query: {'q': query});
    return (data['results'] as List<dynamic>? ?? [])
        .map((e) => GeoPlace.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<RoutePlan> findRoutes(LatLng origin, LatLng destination) async {
    final data = await _request('POST', '/api/v1/routes', body: {
      'origin': latLngToJson(origin),
      'destination': latLngToJson(destination),
      'alternatives': 3,
      'include_context': true,
    });
    return RoutePlan.fromJson(data);
  }

  Future<RouteContext> context(List<LatLng> geometry) async {
    final data = await _request('POST', '/api/v1/context', body: {
      'geometry': geometry.map(latLngToJson).toList(),
      'radius_m': 120,
    });
    return RouteContext.fromJson(data);
  }

  Future<JourneyResult> reassess({
    required LatLng currentLocation,
    required List<LatLng> geometry,
    List<String> previousEstablishmentIds = const [],
    double? previousScore,
  }) async {
    final data = await _request('POST', '/api/v1/journey/reassess', body: {
      'current_location': latLngToJson(currentLocation),
      'geometry': geometry.map(latLngToJson).toList(),
      'previous_establishment_ids': previousEstablishmentIds,
      'previous_score': previousScore,
    });
    return JourneyResult.fromJson(data);
  }
}
