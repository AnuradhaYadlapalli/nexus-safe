import 'package:latlong2/latlong.dart';

LatLng latLngFromJson(Map<String, dynamic> json) =>
    LatLng((json['lat'] as num).toDouble(), (json['lon'] as num).toDouble());

Map<String, dynamic> latLngToJson(LatLng point) => {
      'lat': point.latitude,
      'lon': point.longitude,
    };

class GeoPlace {
  GeoPlace({required this.displayName, required this.point});

  final String displayName;
  final LatLng point;

  factory GeoPlace.fromJson(Map<String, dynamic> json) => GeoPlace(
        displayName: json['display_name'] as String? ?? '',
        point: LatLng(
          (json['lat'] as num).toDouble(),
          (json['lon'] as num).toDouble(),
        ),
      );
}

class ScoreFactor {
  ScoreFactor({
    required this.key,
    required this.label,
    required this.weight,
    required this.value,
    required this.status,
    required this.explanation,
  });

  final String key;
  final String label;
  final double weight;
  final double? value;
  final String status;
  final String explanation;

  bool get available => status == 'available' && value != null;

  factory ScoreFactor.fromJson(Map<String, dynamic> json) => ScoreFactor(
        key: json['key'] as String? ?? '',
        label: json['label'] as String? ?? '',
        weight: (json['weight'] as num?)?.toDouble() ?? 0,
        value: (json['value'] as num?)?.toDouble(),
        status: json['status'] as String? ?? 'unavailable',
        explanation: json['explanation'] as String? ?? '',
      );
}

class ScoreBreakdown {
  ScoreBreakdown({
    required this.score,
    required this.confidence,
    required this.label,
    required this.factors,
    required this.missing,
    required this.summary,
    required this.disclaimer,
  });

  final double? score;
  final double confidence;
  final String label;
  final List<ScoreFactor> factors;
  final List<String> missing;
  final String summary;
  final String disclaimer;

  factory ScoreBreakdown.fromJson(Map<String, dynamic> json) => ScoreBreakdown(
        score: (json['score'] as num?)?.toDouble(),
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
        label: json['label'] as String? ?? 'Not enough data',
        factors: (json['factors'] as List<dynamic>? ?? [])
            .map((e) => ScoreFactor.fromJson(e as Map<String, dynamic>))
            .toList(),
        missing: (json['missing'] as List<dynamic>? ?? []).cast<String>(),
        summary: json['summary'] as String? ?? '',
        disclaimer: json['disclaimer'] as String? ?? '',
      );
}

class CrowdInfo {
  CrowdInfo({required this.status, required this.level, required this.note});

  final String status; // live, usual, unknown, demo
  final String? level;
  final String note;

  String get label {
    switch (status) {
      case 'live':
        return 'Live${level != null ? ' · ${level!}' : ''}';
      case 'usual':
        return 'Usual${level != null ? ' · ${level!}' : ''}';
      case 'demo':
        return 'Demo (not live)';
      default:
        return 'Unknown';
    }
  }

  factory CrowdInfo.fromJson(Map<String, dynamic> json) => CrowdInfo(
        status: json['status'] as String? ?? 'unknown',
        level: json['level'] as String?,
        note: json['note'] as String? ?? '',
      );
}

class Establishment {
  Establishment({
    required this.id,
    required this.name,
    required this.category,
    required this.subcategory,
    required this.point,
    required this.distanceFromRouteM,
    required this.openingHours,
    required this.openingStatus,
    required this.crowd,
  });

  final String id;
  final String? name;
  final String category;
  final String? subcategory;
  final LatLng point;
  final double distanceFromRouteM;
  final String? openingHours;
  final String openingStatus;
  final CrowdInfo crowd;

  String get displayName => name ?? 'Unnamed $category';

  factory Establishment.fromJson(Map<String, dynamic> json) => Establishment(
        id: json['id'] as String? ?? '',
        name: json['name'] as String?,
        category: json['category'] as String? ?? 'Place',
        subcategory: json['subcategory'] as String?,
        point: LatLng(
          (json['lat'] as num).toDouble(),
          (json['lon'] as num).toDouble(),
        ),
        distanceFromRouteM:
            (json['distance_from_route_m'] as num?)?.toDouble() ?? 0,
        openingHours: json['opening_hours'] as String?,
        openingStatus: json['opening_status'] as String? ?? 'unknown',
        crowd: CrowdInfo.fromJson(
          (json['crowd'] as Map<String, dynamic>?) ?? const {},
        ),
      );
}

class RouteOption {
  RouteOption({
    required this.id,
    required this.distanceM,
    required this.durationS,
    required this.geometry,
    this.score,
  });

  final String id;
  final double distanceM;
  final double durationS;
  final List<LatLng> geometry;
  ScoreBreakdown? score;

  String get distanceLabel => distanceM < 1000
      ? '${distanceM.round()} m'
      : '${(distanceM / 1000).toStringAsFixed(1)} km';

  String get durationLabel {
    final minutes = durationS / 60;
    if (minutes < 1) return '< 1 min';
    return '${minutes.round()} min';
  }

  factory RouteOption.fromJson(Map<String, dynamic> json) => RouteOption(
        id: json['id'] as String? ?? '',
        distanceM: (json['distance_m'] as num?)?.toDouble() ?? 0,
        durationS: (json['duration_s'] as num?)?.toDouble() ?? 0,
        geometry: (json['geometry'] as List<dynamic>? ?? [])
            .map((e) => latLngFromJson(e as Map<String, dynamic>))
            .toList(),
        score: json['score'] == null
            ? null
            : ScoreBreakdown.fromJson(json['score'] as Map<String, dynamic>),
      );
}

class RoutePlan {
  RoutePlan({
    required this.routes,
    required this.provider,
    required this.disclaimer,
    this.contextError,
  });

  final List<RouteOption> routes;
  final String provider;
  final String disclaimer;
  final String? contextError;

  factory RoutePlan.fromJson(Map<String, dynamic> json) => RoutePlan(
        routes: (json['routes'] as List<dynamic>? ?? [])
            .map((e) => RouteOption.fromJson(e as Map<String, dynamic>))
            .toList(),
        provider: json['provider'] as String? ?? '',
        disclaimer: json['disclaimer'] as String? ?? '',
        contextError: json['context_error'] as String?,
      );
}

class RouteContext {
  RouteContext({
    required this.establishments,
    required this.truncated,
    required this.radiusM,
    required this.score,
    required this.sources,
    required this.missing,
  });

  final List<Establishment> establishments;
  final bool truncated;
  final int radiusM;
  final ScoreBreakdown score;
  final List<String> sources;
  final List<String> missing;

  factory RouteContext.fromJson(Map<String, dynamic> json) => RouteContext(
        establishments: (json['establishments'] as List<dynamic>? ?? [])
            .map((e) => Establishment.fromJson(e as Map<String, dynamic>))
            .toList(),
        truncated: json['truncated'] as bool? ?? false,
        radiusM: (json['radius_m'] as num?)?.toInt() ?? 120,
        score: ScoreBreakdown.fromJson(
          (json['score'] as Map<String, dynamic>?) ?? const {},
        ),
        sources: (json['data_sources'] as List<dynamic>? ?? []).cast<String>(),
        missing: (json['missing'] as List<dynamic>? ?? []).cast<String>(),
      );
}

class JourneyChange {
  JourneyChange({required this.key, required this.message});

  final String key;
  final String message;

  factory JourneyChange.fromJson(Map<String, dynamic> json) => JourneyChange(
        key: json['key'] as String? ?? '',
        message: json['message'] as String? ?? '',
      );
}

class JourneyResult {
  JourneyResult({
    required this.score,
    required this.establishmentsNearby,
    required this.establishmentIds,
    required this.changes,
    required this.monitoringNote,
  });

  final ScoreBreakdown score;
  final int establishmentsNearby;
  final List<String> establishmentIds;
  final List<JourneyChange> changes;
  final String monitoringNote;

  factory JourneyResult.fromJson(Map<String, dynamic> json) => JourneyResult(
        score: ScoreBreakdown.fromJson(
          (json['score'] as Map<String, dynamic>?) ?? const {},
        ),
        establishmentsNearby:
            (json['establishments_nearby'] as num?)?.toInt() ?? 0,
        establishmentIds:
            (json['establishment_ids'] as List<dynamic>? ?? []).cast<String>(),
        changes: (json['changes'] as List<dynamic>? ?? [])
            .map((e) => JourneyChange.fromJson(e as Map<String, dynamic>))
            .toList(),
        monitoringNote: json['monitoring_note'] as String? ?? '',
      );
}
