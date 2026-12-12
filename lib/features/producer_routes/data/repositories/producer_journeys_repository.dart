import '../../../../core/network/supabase_service.dart';
import '../models/producer_journey.dart';

/// Conserva propiedad y RLS; activa escritura solo tras habilitar la RPC.
class ProducerJourneysRepository {
  ProducerJourneysRepository({SupabaseService? service})
    : _service = service ?? SupabaseService();
  final SupabaseService _service;
  Future<bool> supportsDrafts() async {
    try {
      return await _service.client
              .rpc('rec01_capacidades')
              .timeout(const Duration(seconds: 8)) ==
          true;
    } catch (_) {
      return false;
    }
  }

  Future<void> saveDraft(JourneyDraft draft) async {
    final owner = _service.currentUser?.id;
    if (owner == null || draft.id == null) {
      throw StateError('Sesión terminada.');
    }
    final result = await _service.client
        .rpc(
          (draft.calculation != null || draft.departure != null)
              ? 'rec02_guardar_plan'
              : 'rec01_guardar_borrador',
          params: {
            'p_id_recorrido': draft.id,
            'p_titulo': draft.title,
            if (draft.calculation != null || draft.departure != null) ...{
              'p_salida': draft.departure?.toUtc().toIso8601String(),
              'p_calculo': draft.calculation?.toGeometry(),
            },
            'p_paradas': [
              for (final s in draft.stops)
                {
                  'nombre': s.name,
                  'latitud': s.point.latitude,
                  'longitud': s.point.longitude,
                  'id_punto_frecuente': s.frequentPointId,
                  if (s.visitRequestId != null)
                    'id_solicitud_visita': s.visitRequestId,
                  'duracion_visita_minutos': s.visitMinutes,
                },
            ],
          },
        )
        .timeout(const Duration(seconds: 12));
    if (_service.currentUser?.id != owner || result != draft.id) {
      throw StateError('No se pudo confirmar el guardado.');
    }
  }

  Future<List<ProducerJourney>> listMine() async {
    final owner = _service.currentUser?.id;
    if (owner == null) throw StateError('Sesión terminada.');
    final rows = await _service.client
        .from('recorridos')
        .select(
          'id_recorrido,titulo,estado,salida_at,geometria,distancia_metros,duracion_segundos,'
          'recorrido_paradas(*)',
        )
        .eq('id_productor', owner)
        .order('salida_at', ascending: false);
    if (_service.currentUser?.id != owner) {
      throw StateError('La sesión cambió.');
    }
    return rows.map(ProducerJourney.fromMap).toList();
  }
}
