import 'journey_calculation.dart';

import 'package:latlong2/latlong.dart';

class JourneyStop {
  const JourneyStop({
    required this.name,
    required this.point,
    this.frequentPointId,
    this.visitRequestId,
    this.visitMinutes = 0,
  });
  final String name;
  final LatLng point;
  final String? frequentPointId;
  final String? visitRequestId;
  final int visitMinutes;
  JourneyStop copyWith({String? name, LatLng? point, int? visitMinutes}) =>
      JourneyStop(
        name: name ?? this.name,
        point: point ?? this.point,
        frequentPointId: frequentPointId,
        visitRequestId: visitRequestId,
        visitMinutes: visitMinutes ?? this.visitMinutes,
      );
  factory JourneyStop.fromMap(Map<String, dynamic> row) => JourneyStop(
    name: row['nombre'] as String,
    point: LatLng(
      (row['latitud'] as num).toDouble(),
      (row['longitud'] as num).toDouble(),
    ),
    frequentPointId: row['id_punto_frecuente'] as String?,
    visitRequestId: row['id_solicitud_visita'] as String?,
    visitMinutes: (row['duracion_visita_minutos'] as num?)?.toInt() ?? 0,
  );
}

class ProducerJourney {
  const ProducerJourney({
    required this.id,
    required this.title,
    required this.status,
    required this.departure,
    required this.stops,
    this.distanceMeters,
    this.durationSeconds,
    this.calculation,
  });
  final JourneyCalculation? calculation;
  final String id, title, status;
  final DateTime? departure;
  final List<JourneyStop> stops;
  final double? distanceMeters;
  final int? durationSeconds;
  factory ProducerJourney.fromMap(Map<String, dynamic> row) {
    final stops = List<Map<String, dynamic>>.from(
      row['recorrido_paradas'] as List? ?? [],
    )..sort((a, b) => (a['orden'] as num).compareTo(b['orden'] as num));
    return ProducerJourney(
      id: row['id_recorrido'] as String,
      title: row['titulo'] as String,
      status: row['estado'] as String,
      departure: DateTime.tryParse(row['salida_at'] as String? ?? '')
          ?.toLocal(),
      stops: List.unmodifiable(stops.map(JourneyStop.fromMap)),
      calculation: JourneyCalculation.fromGeometry(
        row['geometria'],
        stops.map(JourneyStop.fromMap).map((s) => s.point).toList(),
      ),
      distanceMeters: (row['distancia_metros'] as num?)?.toDouble(),
      durationSeconds: (row['duracion_segundos'] as num?)?.toInt(),
    );
  }
}

List<DateTime?> plannedJourneyArrivals(
  List<JourneyStop> stops,
  JourneyCalculation? calculation,
  DateTime? departure,
) {
  if (departure == null ||
      calculation == null ||
      calculation.legs.length != stops.length - 1) {
    return List.filled(stops.length, null);
  }
  var seconds = 0.0;
  final arrivals = <DateTime?>[];
  for (var i = 0; i < stops.length; i++) {
    if (i > 0) seconds += calculation.legs[i - 1].durationSeconds;
    if (i > 1) seconds += stops[i - 1].visitMinutes * 60;
    arrivals.add(
      departure.add(Duration(milliseconds: (seconds * 1000).round())),
    );
  }
  return arrivals;
}

class JourneyDraft {
  const JourneyDraft({
    required this.title,
    required this.stops,
    this.id,
    this.departure,
    this.calculation,
  });
  final String? id;
  final DateTime? departure;
  final JourneyCalculation? calculation;
  final String title;
  final List<JourneyStop> stops;
}
