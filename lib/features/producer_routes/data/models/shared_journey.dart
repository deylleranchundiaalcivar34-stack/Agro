import 'package:latlong2/latlong.dart';

class JourneyShareAuthorization {
  const JourneyShareAuthorization({
    required this.id,
    required this.version,
    required this.active,
    required this.location,
    required this.title,
    required this.selection,
  });
  final String id, title;
  final int version;
  final bool active, location;
  final List<Map<String, dynamic>> selection;
  factory JourneyShareAuthorization.fromMap(Map<String, dynamic> r) =>
      JourneyShareAuthorization(
        id: r['id'],
        version: r['version'],
        active: r['activo'],
        location: r['ubicacion'],
        title: r['titulo'],
        selection: List<Map<String, dynamic>>.from(r['seleccion']),
      );
}

class SharedJourneyPoint {
  SharedJourneyPoint(Map<String, dynamic> r)
    : name = r['nombre'],
      point = LatLng(
        (r['latitud'] as num).toDouble(),
        (r['longitud'] as num).toDouble(),
      ),
      arrival = DateTime.tryParse(r['horario'] ?? ''),
      timeKind = r['tipo_horario'] as String?,
      state = r['estado'];
  final String name, state;
  final String? timeKind;
  final LatLng point;
  final DateTime? arrival;
  String get timeLabel => switch (timeKind) {
    'planificado' => 'Horario planificado',
    'real' => 'Llegada registrada',
    'estimado_actualizado' => 'Horario estimado actualizado',
    _ => 'Horario compartido · origen no indicado',
  };
}

class SharedJourney {
  SharedJourney(Map<String, dynamic> r)
    : id = r['id'],
      producerId = r['productor'],
      producer = (r['nombre_productor'] as String?)?.trim().isNotEmpty == true
          ? r['nombre_productor']
          : RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}$')
                .hasMatch(r['productor'])
          ? 'Productor'
          : r['productor'],
      title = r['titulo'],
      state = r['estado'],
      requestsAllowed = r['admite_solicitudes'] as bool?,
      points = [
        for (final p in r['puntos'])
          SharedJourneyPoint(Map<String, dynamic>.from(p)),
      ],
      location = r['ubicacion'] == null
          ? null
          : LatLng(
              (r['ubicacion']['latitud'] as num).toDouble(),
              (r['ubicacion']['longitud'] as num).toDouble(),
            ),
      updated = DateTime.tryParse(
        r['ubicacion']?['actualizada_at'] ?? r['ultima_senal_at'] ?? '',
      ),
      expires = DateTime.tryParse(r['ubicacion']?['caduca_at'] ?? '');
  final String id, producerId, producer, title, state;
  final bool? requestsAllowed;
  bool get acceptsRequests =>
      requestsAllowed != false &&
      (state == 'programada' || state == 'en_curso');
  final List<SharedJourneyPoint> points;
  final LatLng? location;
  final DateTime? updated, expires;
  LatLng? visibleLocation(DateTime now) =>
      state == 'en_curso' && expires != null && expires!.isAfter(now)
      ? location
      : null;
}

class JourneySharingSignal {
  const JourneySharingSignal({
    this.id,
    this.version,
    this.revoked = false,
    this.disconnected = false,
  });
  final String? id;
  final int? version;
  final bool revoked, disconnected;
}
