import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../../../chat/data/repositories/commercial_push.dart';
import '../models/visit_request.dart';
import 'journey_sharing_repository.dart';
import 'journey_schedule_repository.dart';

class VisitRequestsRepository {
  VisitRequestsRepository({SupabaseService? service})
    : _service = service ?? SupabaseService();
  final SupabaseService _service;
  String? get account => _service.currentUser?.id;

  Future<String?> publicBuyerName() async {
    final owner = account;
    return owner == null ? null : publicProducerName(owner);
  }

  Future<bool> supportsVisitMessage() async {
    try {
      final result = await _rpc('rec06_capacidades', {});
      return result is Map && result['mensaje'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> publicProducerName(String producer) async {
    final owner = account;
    if (owner == null) return null;
    try {
      final row = await _service.client
          .from('perfiles_contacto_publicos')
          .select('nombre_publico')
          .eq('id_usuario', producer)
          .maybeSingle()
          .timeout(const Duration(seconds: 3));
      if (owner != account) return null;
      final name = (row?['nombre_publico'] as String?)?.trim();
      return name == null || name.isEmpty ? null : name;
    } catch (_) {
      return null;
    }
  }

  Future<dynamic> _rpc(String name, Map<String, dynamic> params) async {
    final owner = account;
    if (owner == null) throw StateError('Inicia sesión.');
    try {
      final result = await _service.client
          .rpc(name, params: params)
          .timeout(const Duration(seconds: 12));
      if (owner != account) throw StateError('La sesión cambió.');
      return result;
    } on PostgrestException catch (e) {
      if (['PGRST202', '42883'].contains(e.code)) throw SchedulingUnavailable();
      if (e.code == '23505') {
        throw StateError(
          'Ya existe esa solicitud o ya está incorporada. Actualiza la lista.',
        );
      }
      if (['23514', '40001', '42501'].contains(e.code)) {
        throw StateError(e.message);
      }
      rethrow;
    }
  }

  Future<List<VisitRequest>> list({String? id}) async {
    final owner = account;
    final rows = [
      for (final row in await _rpc('rec06_listar', {'p_id': id}) as List)
        Map<String, dynamic>.from(row),
    ];
    final ids = {
      for (final row in rows)
        (row['id_comprador'] == owner
                ? row['id_productor']
                : row['id_comprador'])
            as String,
    };
    final names = <String, String>{};
    // Solo nombres públicos de participantes de solicitudes autorizadas; sin teléfonos.
    if (ids.isNotEmpty) {
      try {
        final profiles = await _service.client
            .from('perfiles_contacto_publicos')
            .select('id_usuario,nombre_publico')
            .inFilter('id_usuario', ids.toList())
            .timeout(const Duration(seconds: 3));
        for (final profile in profiles) {
          final name = (profile['nombre_publico'] as String?)?.trim();
          if (name != null && name.isNotEmpty) {
            names[profile['id_usuario'] as String] = name;
          }
        }
      } catch (_) {
        /* Un nombre no disponible no bloquea las solicitudes. */
      }
    }
    if (account != owner) throw StateError('La sesión cambió.');
    return [
      for (final row in rows)
        VisitRequest.fromMap({
          ...row,
          'nombre_comprador': names[row['id_comprador']],
          'nombre_productor': names[row['id_productor']],
        }),
    ];
  }

  Future<void> _mutate(String name, Map<String, dynamic> params) async {
    final owner = account;
    final result = await _rpc(name, params);
    final event = result['evento_id'] as String?;
    if (event != null && owner != null) {
      unawaited(sendCommercialPush(_service, owner, 'visit_request', event));
    }
  }

  Future<void> create({
    required String id,
    required String sharedId,
    required String name,
    required double latitude,
    required double longitude,
    required DateTime time,
    required int minutes,
    String? message,
  }) => _mutate(message == null ? 'rec06_crear' : 'rec06_crear_con_mensaje', {
    'p_id': id,
    'p_compartido': sharedId,
    'p_nombre': name,
    'p_lat': latitude,
    'p_lon': longitude,
    'p_horario': time.toUtc().toIso8601String(),
    'p_minutos': minutes,
    'p_mensaje': ?message,
  });
  Future<void> respond(VisitRequest request, String action, {DateTime? time}) =>
      _mutate('rec06_responder', {
        'p_id': request.id,
        'p_version': request.version,
        'p_accion': action,
        'p_horario': time?.toUtc().toIso8601String(),
      });
  Future<void> incorporate(VisitRequest request, String journey) async {
    await _rpc('rec06_incorporar', {
      'p_id': request.id,
      'p_version': request.version,
      'p_recorrido': journey,
    });
  }

  Stream<void> changes() => JourneySharingRepository(service: _service)
      .changes(topic: 'agro-visitas:$account')
      .map<void>((event) {
        if (event.disconnected) {
          throw StateError(
            'Realtime desconectado. Actualiza para consultar las solicitudes.',
          );
        }
      });
}
