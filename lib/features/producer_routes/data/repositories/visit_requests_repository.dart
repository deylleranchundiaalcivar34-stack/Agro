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

  Future<List<VisitRequest>> list({String? id}) async => [
    for (final row in await _rpc('rec06_listar', {'p_id': id}) as List)
      VisitRequest.fromMap(Map<String, dynamic>.from(row)),
  ];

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
  }) => _mutate('rec06_crear', {
    'p_id': id,
    'p_compartido': sharedId,
    'p_nombre': name,
    'p_lat': latitude,
    'p_lon': longitude,
    'p_horario': time.toUtc().toIso8601String(),
    'p_minutos': minutes,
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
