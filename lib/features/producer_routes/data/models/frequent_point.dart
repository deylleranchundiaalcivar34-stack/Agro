import 'package:latlong2/latlong.dart';

class FrequentPoint {
  const FrequentPoint({
    required this.id,
    required this.name,
    required this.coordinates,
  });

  final String id;
  final String name;
  final LatLng coordinates;

  factory FrequentPoint.fromMap(Map<String, dynamic> row) => FrequentPoint(
    id: row['id_punto'] as String,
    name: row['nombre'] as String,
    coordinates: LatLng(
      (row['latitud'] as num).toDouble(),
      (row['longitud'] as num).toDouble(),
    ),
  );
}
