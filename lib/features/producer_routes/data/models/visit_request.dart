import 'package:latlong2/latlong.dart';

class VisitRequest {
  VisitRequest.fromMap(Map<String, dynamic> row)
    : id = row['id_solicitud'],
      buyerId = row['id_comprador'],
      producerId = row['id_productor'],
      buyerName = (row['nombre_comprador'] as String?)?.trim(),
      producerName = (row['nombre_productor'] as String?)?.trim(),
      message = (row['mensaje'] as String?)?.trim(),
      proposerId = row['id_proponente'],
      name = row['nombre_lugar'],
      state = row['estado'],
      version = row['version'],
      minutes = row['duracion_minutos'],
      time = DateTime.parse(row['horario_at']),
      point = LatLng(
        (row['latitud'] as num).toDouble(),
        (row['longitud'] as num).toDouble(),
      ),
      incorporated = row['incorporada'] == true;
  final String id, buyerId, producerId, proposerId, name, state;
  final String? buyerName, producerName;
  final String? message;
  final int version, minutes;
  final DateTime time;
  final LatLng point;
  final bool incorporated;
  bool get open => state == 'pendiente' || state == 'alternativa';
  bool canAccept(String actor) =>
      open && actor != proposerId && (actor == buyerId || actor == producerId);
  bool canCancel(String actor) =>
      (actor == buyerId || actor == producerId) &&
      (open || state == 'aceptada');
  static const labels = {
    'pendiente': 'Pendiente',
    'alternativa': 'Horario alternativo',
    'aceptada': 'Aceptada',
    'rechazada': 'Rechazada',
    'cancelada': 'Cancelada',
  };
}
