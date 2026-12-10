import '../../../../core/network/supabase_service.dart';
import '../models/producer_journey.dart';

/// Solo lectura: conserva propiedad y RLS del esquema actual.
class ProducerJourneysRepository {
  ProducerJourneysRepository({SupabaseService? service})
    : _service = service ?? SupabaseService();
  final SupabaseService _service;
  Future<List<ProducerJourney>> listMine() async {
    final owner = _service.currentUser?.id;
    if (owner == null) throw StateError('Sesión terminada.');
    final rows = await _service.client
        .from('recorridos')
        .select(
          'id_recorrido,titulo,estado,salida_at,distancia_metros,duracion_segundos,'
          'recorrido_paradas(nombre,latitud,longitud,orden,id_punto_frecuente,duracion_visita_minutos)',
        )
        .eq('id_productor', owner)
        .order('salida_at', ascending: false);
    if (_service.currentUser?.id != owner) {
      throw StateError('La sesión cambió.');
    }
    return rows.map(ProducerJourney.fromMap).toList();
  }
}
