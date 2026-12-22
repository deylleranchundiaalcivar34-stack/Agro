import '../../../../core/constants/app_routes.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../chat/data/repositories/chat_repository.dart';
import '../../../chat/data/repositories/contact_requests_repository.dart';
import '../../../chat/utils/chat_notification_route.dart';
import '../../../products/data/models/product_result_filter.dart';
import '../models/profile_notification.dart';

typedef NotificationLookup = Future<dynamic> Function(String type, String id);

/// Ambos accesos (bandeja y FCM) resuelven registros con la sesión/RLS actuales.
class NotificationDestination {
  NotificationDestination(SupabaseService service)
    : this.withLookup(
        account: () => service.currentUser?.id,
        lookup: (type, id) async => switch (type) {
          'visita_comercial' => await service.client.rpc(
            'rec06_listar',
            params: {'p_id': id},
          ),
          'purchase' || 'negotiation' => await service.client.rpc(
            'chat06_resolver_aviso',
            params: {'p_tipo': type, 'p_referencia': id},
          ),
          'chat' => (await ChatRepository(
            supabaseService: service,
          ).get(id))?.id,
          'solicitud_contacto' =>
            await service.client
                .from('chat03_tarjetas_solicitud')
                .select('id_conversacion')
                .eq('id_solicitud', id)
                .maybeSingle(),
          'revision_comercial' =>
            await service.client
                .from('productos')
                .select('id_producto,id_productor')
                .eq('id_producto', id)
                .maybeSingle(),
          _ => null,
        },
        resolveRequest: ContactRequestsRepository(supabaseService: service)
            .conversationForRequest,
      );
  NotificationDestination.withLookup({
    required this.account,
    required NotificationLookup lookup,
    this.resolveRequest,
  }) : _lookup = lookup;
  final String? Function() account;
  final NotificationLookup _lookup;
  final Future<String?> Function(String)? resolveRequest;
  Future<String?> resolve(ProfileNotification item, String owner) async {
    void check() {
      if (owner.isEmpty || account() != owner)
        throw StateError('La sesión cambió.');
    }

    check();
    final id = item.referenceId, type = item.referenceType;
    if (id == null || type == null) return null;
    if (!ProductResultFilter.validId(id))
      throw StateError('Referencia inválida.');
    final result = await _lookup(type, id);
    check();
    String? destination;
    switch (type) {
      case 'visita_comercial':
        if (result is! List ||
            !result.any((r) => r is Map && r['id_solicitud'] == id))
          throw StateError('Visita no disponible.');
        destination = await chatNotificationRoute(
          kind: 'visit_request',
          visitRequestId: id,
        );
      case 'revision_comercial':
        if (result is! Map ||
            result['id_producto'] != id ||
            result['id_productor'] != owner)
          throw StateError('Producto no disponible.');
        destination = '${AppRoutes.products}/$id';
      case 'chat':
        if (result is! String || !ProductResultFilter.validId(result))
          throw StateError('Conversación no disponible.');
        destination = await chatNotificationRoute(
          kind: 'message',
          chatId: result,
        );
      case 'solicitud_contacto':
        if (result is! Map) throw StateError('Solicitud no disponible.');
        destination = await chatNotificationRoute(
          kind: 'contact_request',
          chatId: result['id_conversacion'] as String?,
          requestId: id,
          resolveRequest: resolveRequest,
        );
      case 'purchase' || 'negotiation':
        if (result is! Map) throw StateError('Operación no disponible.');
        destination = await chatNotificationRoute(
          kind: type,
          chatId: result['chat_id'] as String?,
          requestId: result['request_id'] as String?,
          purchaseId: result['purchase_id'] as String?,
          negotiationId: result['negotiation_id'] as String?,
          resolveRequest: resolveRequest,
        );
    }
    check();
    return destination;
  }
}
