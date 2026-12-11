import 'package:flutter_test/flutter_test.dart';
import 'package:nexus_safe/models/models.dart';

void main() {
  test('route option parses geometry, distance and score', () {
    final route = RouteOption.fromJson({
      'id': 'route-1',
      'distance_m': 1520.4,
      'duration_s': 1200.0,
      'geometry': [
        {'lat': 51.5, 'lon': -0.12},
        {'lat': 51.51, 'lon': -0.122},
      ],
      'score': {
        'score': 62.5,
        'confidence': 85.0,
        'label': 'Moderate contextual activity',
        'factors': [
          {
            'key': 'crowd_data',
            'label': 'Crowd activity data availability',
            'weight': 15.0,
            'value': null,
            'status': 'unavailable',
            'explanation': 'No crowd provider is configured.',
          }
        ],
        'missing': ['Crowd activity data'],
        'summary': 'Indicative contextual score 62/100.',
        'disclaimer': 'Not a safety probability.',
      },
    });

    expect(route.geometry.length, 2);
    expect(route.distanceLabel, '1.5 km');
    expect(route.durationLabel, '20 min');
    expect(route.score?.score, 62.5);
    expect(route.score?.factors.single.available, isFalse);
    expect(route.score?.missing, contains('Crowd activity data'));
  });

  test('unknown crowd is labelled Unknown, never live', () {
    final place = Establishment.fromJson({
      'id': 'node/1',
      'name': 'Corner Cafe',
      'category': 'Cafe',
      'lat': 51.5,
      'lon': -0.12,
      'distance_from_route_m': 24.4,
      'opening_hours': null,
      'opening_status': 'untagged',
      'crowd': {'status': 'unknown', 'level': null, 'note': 'No verified crowd data.'},
    });

    expect(place.displayName, 'Corner Cafe');
    expect(place.crowd.label, 'Unknown');
    expect(place.openingHours, isNull);
  });

  test('demo crowd is labelled as demo', () {
    final place = Establishment.fromJson({
      'id': 'node/2',
      'category': 'Shop',
      'lat': 51.5,
      'lon': -0.12,
      'distance_from_route_m': 5,
      'crowd': {'status': 'demo', 'level': 'high', 'note': 'Demo only.'},
    });
    expect(place.crowd.label, contains('Demo'));
  });

  test('scoreless route is displayed without a number', () {
    final route = RouteOption.fromJson({
      'id': 'route-1',
      'distance_m': 300,
      'duration_s': 240,
      'geometry': [
        {'lat': 51.5, 'lon': -0.12},
        {'lat': 51.501, 'lon': -0.121},
      ],
      'score': null,
    });
    expect(route.score, isNull);
  });
}
