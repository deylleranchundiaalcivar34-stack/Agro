import 'package:latlong2/latlong.dart';

class FrequentPointDetails {
  const FrequentPointDetails({
    this.type = 'otro',
    this.reference,
    this.visitMinutes = 0,
    this.provinceCode,
    this.cantonCode,
  });
  final String type;
  final String? reference, provinceCode, cantonCode;
  final int visitMinutes;
  Map<String, dynamic> toMap() => {
    'tipo_lugar': type,
    'referencia': reference,
    'duracion_visita_minutos': visitMinutes,
    'provincia_codigo': provinceCode,
    'canton_codigo': cantonCode,
  };
}

class FrequentPoint {
  const FrequentPoint({
    required this.id,
    required this.name,
    required this.coordinates,
    this.details = const FrequentPointDetails(),
  });
  final String id, name;
  final LatLng coordinates;
  final FrequentPointDetails details;
  factory FrequentPoint.fromMap(Map<String, dynamic> row) => FrequentPoint(
    id: row['id_punto'] as String,
    name: row['nombre'] as String,
    coordinates: LatLng(
      (row['latitud'] as num).toDouble(),
      (row['longitud'] as num).toDouble(),
    ),
    details: FrequentPointDetails(
      type: row['tipo_lugar'] as String? ?? 'otro',
      reference: row['referencia'] as String?,
      visitMinutes: (row['duracion_visita_minutos'] as num?)?.toInt() ?? 0,
      provinceCode: row['provincia_codigo'] as String?,
      cantonCode: row['canton_codigo'] as String?,
    ),
  );
}
