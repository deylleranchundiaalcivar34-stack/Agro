import 'dart:async';

import '../../../../core/network/supabase_service.dart';
import '../models/contact_request.dart';

/// Gestiona solicitudes de contacto y respuestas del productor.
class ContactRequestsRepository {
  ContactRequestsRepository({required SupabaseService supabaseService})
    : _service = supabaseService;

  final SupabaseService _service;

  String get currentUserId =>
      _service.currentUser?.id ??
      (throw StateError('Inicia sesion para continuar.'));

  static const _select =
      'id_solicitud,id_producto,id_comprador,cantidad_solicitada,'
      'mensaje_inicial,estado_solicitud,id_chat,created_at,'
      'producto:productos!solicitudes_contacto_id_producto_fkey(nombre_producto,unidad_medida)';

  /// Registra la consulta y solicita una notificacion al destinatario.
  Future<ContactRequest> create({
    required String productId,
    required double quantity,
    required String initialMessage,
  }) async {
    final row = await _service.client
        .from('solicitudes_contacto')
        .insert({
          'id_producto': productId,
          'id_comprador': currentUserId,
          'cantidad_solicitada': quantity,
          'mensaje_inicial': initialMessage.trim(),
        })
        .select(_select)
        .single();
    _sendPush('contact_request', row['id_solicitud'] as String);
    return ContactRequest.fromMap(row);
  }

  /// Carga las solicitudes accesibles y sus nombres publicos.
  Future<List<ContactRequest>> listMine() async {
    final rows = await _service.client
        .from('solicitudes_contacto')
        .select(_select)
        .order('created_at', ascending: false);
    final requestRows = (rows as List).cast<Map<String, dynamic>>();
    if (requestRows.isEmpty) return const [];

    final buyerIds = requestRows
        .map((row) => row['id_comprador'] as String?)
        .whereType<String>()
        .toSet()
        .toList(growable: false);
    final buyerRows = buyerIds.isEmpty
        ? const <dynamic>[]
        : await _service.client
              .from('perfiles_contacto_publicos')
              .select('id_usuario,nombre_publico')
              .inFilter('id_usuario', buyerIds);
    final buyerNames = {
      for (final row in buyerRows)
        row['id_usuario'] as String: row['nombre_publico'] as String?,
    };

    return requestRows
        .map(
          (row) => ContactRequest.fromMap({
            ...row,
            'comprador': {'nombre_publico': buyerNames[row['id_comprador']]},
          }),
        )
        .toList(growable: false);
  }

  /// Responde a una solicitud mediante la operacion del servidor.
  Future<String?> respond({
    required String requestId,
    required bool accept,
  }) async {
    final result = await _service.client.rpc(
      'respond_to_contact_request',
      params: {'p_solicitud': requestId, 'p_aceptar': accept},
    );
    _sendPush('contact_response', requestId);
    return result as String?;
  }

  void _sendPush(String eventType, String referenceId) {
    unawaited(_invokePush(eventType, referenceId));
  }

  /// Intenta enviar una notificacion sin revertir la solicitud guardada.
  Future<void> _invokePush(String eventType, String referenceId) async {
    try {
      await _service.client.functions.invoke(
        'send-push',
        body: {'event_type': eventType, 'reference_id': referenceId},
      );
    } catch (_) {
      // El guardado de la solicitud no depende del servicio push.
    }
  }
}
