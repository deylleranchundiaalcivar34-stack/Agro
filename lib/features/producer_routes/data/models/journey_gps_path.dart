import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Coordenadas métricas y acumulados preparados una sola vez fuera del hilo UI.
class JourneyGpsPath {
  JourneyGpsPath._(
    this.x,
    this.y,
    this.along,
    this.stops,
    this.latitude,
    this.longitude,
    this.cosine,
  );
  final List<double> x, y, along, stops;
  final double latitude, longitude, cosine;
  double get length => along.last;
  static const _metersPerDegree = 111195.0802;
  factory JourneyGpsPath.prepare(List<LatLng> points, List<LatLng> waypoints) {
    final origin = points.first;
    final cosine = math.cos(origin.latitude * math.pi / 180);
    final x = <double>[], y = <double>[], along = <double>[];
    for (final point in points) {
      x.add((point.longitude - origin.longitude) * _metersPerDegree * cosine);
      y.add((point.latitude - origin.latitude) * _metersPerDegree);
      final i = x.length - 1;
      along.add(
        i == 0
            ? 0
            : along.last +
                  math.sqrt(
                    math.pow(x[i] - x[i - 1], 2) + math.pow(y[i] - y[i - 1], 2),
                  ),
      );
    }
    final result = JourneyGpsPath._(
      x,
      y,
      along,
      [],
      origin.latitude,
      origin.longitude,
      cosine,
    );
    for (final point in waypoints) {
      result.stops.add(
        result.project(point, minimum: result.stops.lastOrNull ?? 0).along,
      );
    }
    return result;
  }

  PathProjection project(LatLng point, {double minimum = 0, double? maximum}) {
    final px = (point.longitude - longitude) * _metersPerDegree * cosine;
    final py = (point.latitude - latitude) * _metersPerDegree;
    var best = double.infinity, bestAlong = minimum;
    final limit = maximum ?? length;
    for (var i = 0; i < x.length - 1; i++) {
      if (along[i + 1] < minimum || along[i] > limit) continue;
      final dx = x[i + 1] - x[i], dy = y[i + 1] - y[i];
      final size = along[i + 1] - along[i];
      final lower = size == 0
          ? 0.0
          : ((minimum - along[i]) / size).clamp(0.0, 1.0);
      final upper = size == 0
          ? 1.0
          : ((limit - along[i]) / size).clamp(0.0, 1.0);
      final t =
          (size == 0
                  ? 0.0
                  : ((px - x[i]) * dx + (py - y[i]) * dy) / (size * size))
              .clamp(lower, upper);
      final distance =
          math.pow(px - x[i] - t * dx, 2) + math.pow(py - y[i] - t * dy, 2);
      if (distance < best) {
        best = distance.toDouble();
        bestAlong = along[i] + t * size;
      }
    }
    return PathProjection(bestAlong, math.sqrt(best));
  }
}

class PathProjection {
  const PathProjection(this.along, this.crossTrack);
  final double along, crossTrack;
}

class JourneyGpsPathRequest {
  JourneyGpsPathRequest(this.points, this.stops);
  final List<LatLng> points, stops;
}

JourneyGpsPath prepareJourneyGpsPath(JourneyGpsPathRequest value) =>
    JourneyGpsPath.prepare(value.points, value.stops);

class JourneyGpsEstimate {
  const JourneyGpsEstimate({
    required this.meters,
    required this.seconds,
    required this.distanceToStop,
    required this.crossTrack,
    required this.near,
  });
  final double meters, seconds, distanceToStop, crossTrack;
  final bool near;
}
