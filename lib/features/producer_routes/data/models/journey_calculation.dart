import 'package:latlong2/latlong.dart';

import '../../../map/data/models/route_preview.dart';

class JourneyLeg {
  const JourneyLeg(this.distanceMeters, this.durationSeconds);
  final double distanceMeters, durationSeconds;
  Map<String, dynamic> toMap() => {
    'distanceMeters': distanceMeters,
    'durationSeconds': durationSeconds,
  };
}

class JourneyCalculation {
  JourneyCalculation({
    required this.route,
    required List<JourneyLeg> legs,
    required List<LatLng> waypoints,
    this.snappedDistancesMeters,
  }) : legs = List.unmodifiable(legs),
       waypoints = List.unmodifiable(waypoints);
  final RoutePreview route;
  final List<JourneyLeg> legs;
  final List<LatLng> waypoints;
  final List<double>? snappedDistancesMeters;
  factory JourneyCalculation.fromMap(
    Map<String, dynamic> data,
    List<LatLng> waypoints,
  ) {
    final route = RoutePreview.fromMap(data);
    final raw = data['segments'];
    if (waypoints.length < 2 ||
        waypoints.length > 12 ||
        raw is! List ||
        raw.length != waypoints.length - 1 ||
        route.points.length > 100000) {
      throw const FormatException('El servicio no devolvió todos los tramos.');
    }
    final legs = raw.map((e) {
      if (e is! Map) throw const FormatException('Tramo inválido.');
      final d = (e['distanceMeters'] as num?)?.toDouble(),
          t = (e['durationSeconds'] as num?)?.toDouble();
      if (d == null ||
          t == null ||
          !d.isFinite ||
          !t.isFinite ||
          d < 0 ||
          t < 0) {
        throw const FormatException('Tramo inválido.');
      }
      return JourneyLeg(d, t);
    }).toList();
    if ((legs.fold<double>(0, (s, l) => s + l.distanceMeters) -
                    route.distanceMeters)
                .abs() >
            2 ||
        (legs.fold<double>(0, (s, l) => s + l.durationSeconds) -
                    route.durationSeconds)
                .abs() >
            2) {
      throw const FormatException(
        'Los totales del recorrido son inconsistentes.',
      );
    }
    final rawSnap = data['snappedDistancesMeters'];
    final snap =
        rawSnap is List &&
            rawSnap.length == waypoints.length &&
            rawSnap.every((v) => v is num && v.isFinite && v >= 0)
        ? List<double>.unmodifiable(rawSnap.map((v) => (v as num).toDouble()))
        : null;
    return JourneyCalculation(
      route: route,
      legs: legs,
      waypoints: waypoints,
      snappedDistancesMeters: snap,
    );
  }
  Map<String, dynamic> toGeometry() => {
    if (snappedDistancesMeters != null)
      'snappedDistancesMeters': snappedDistancesMeters,
    'type': 'LineString',
    'coordinates': [
      for (final p in route.points) [p.longitude, p.latitude],
    ],
    'waypoints': [
      for (final p in waypoints) [p.longitude, p.latitude],
    ],
    'segments': legs.map((l) => l.toMap()).toList(),
    'distanceMeters': route.distanceMeters,
    'durationSeconds': route.durationSeconds,
  };
  static JourneyCalculation? fromGeometry(
    Object? value,
    List<LatLng> waypoints,
  ) {
    if (value is! Map || value['type'] != 'LineString') return null;
    try {
      final saved = List.from(value['waypoints'] as List);
      if (saved.length != waypoints.length) return null;
      for (var i = 0; i < saved.length; i++) {
        if (saved[i][0] != waypoints[i].longitude ||
            saved[i][1] != waypoints[i].latitude) {
          return null;
        }
      }
      return JourneyCalculation.fromMap({
        ...Map<String, dynamic>.from(value),
        'points': [
          for (final p in value['coordinates'] as List)
            {'longitude': p[0], 'latitude': p[1]},
        ],
      }, waypoints);
    } catch (_) {
      return null;
    }
  }
}
