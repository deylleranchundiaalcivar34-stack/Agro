import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/organic_offer.dart';
import '../../../products/data/services/organic_offers_service.dart';
import '../models/consultation_context.dart';
import '../models/contact_request.dart';
import '../models/unified_chat.dart';
import 'chat_realtime.dart';

/// Gestiona solicitudes de contacto comerciales y orgánicas, y respuestas del productor.
class ContactRequestsRepository {
  ContactRequestsRepository({
    required SupabaseService supabaseService,
    SharedPreferencesAsync? storage,
    bool? organicEnabled,
  }) : _service = supabaseService,
       _storageOverride = storage,
       _organicEnabled = organicEnabled ?? organicOffersEnabled;

  final SupabaseService _service;
  final SharedPreferencesAsync? _storageOverride;
  final bool _organicEnabled;
  static final _activeRequests = <String, Future<ContactRequest>>{};

  SharedPreferencesAsync get _storage =>
      _storageOverride ?? SharedPreferencesAsync();

  bool get isOrganicEnabled => _organicEnabled;

  String get currentUserId =>
      _service.currentUser?.id ??
      (throw StateError('Inicia sesion para continuar.'));

  static const _select =
      'id_solicitud,id_producto,id_comprador,cantidad_solicitada,'
      'mensaje_inicial,estado_solicitud,id_chat,created_at,'
      'producto:productos!solicitudes_contacto_id_producto_fkey(nombre_producto,unidad_medida)';

  Stream<void> changes(String account) =>
      ChatRealtime.changes(_service, account);

  /// La consulta pendiente tiene prioridad sobre una aceptación anterior.
  Future<ContactRequest?> readProductContact({
    required String account,
    required String productId,
  }) async {
    if (currentUserId != account) throw StateError('La sesión cambió.');
    final row = await _service.client
        .from(
          unifiedChatEnabled
              ? 'chat03_tarjetas_solicitud'
              : 'solicitudes_contacto',
        )
        .select(
          unifiedChatEnabled
              ? 'id_solicitud,id_producto,id_comprador,id_conversacion,estado_solicitud'
              : 'id_solicitud,id_producto,id_comprador,id_chat,estado_solicitud',
        )
        .eq('id_comprador', account)
        .eq('id_producto', productId)
        .inFilter('estado_solicitud', ['pendiente', 'aceptada'])
        .order('estado_solicitud', ascending: false)
        .order('created_at', ascending: false)
        .order('id_solicitud')
        .limit(1)
        .maybeSingle();
    if (currentUserId != account) throw StateError('La sesión cambió.');
    return row == null ? null : ContactRequest.fromMap(row);
  }

  /// Envía la consulta canónica y recupera su proyección después del guardado.
  Future<ContactRequest> createWithRetry({
    required String productId,
    required double quantity,
    required String initialMessage,
  }) {
    final account = currentUserId;
    final argumentId = const Uuid().v5(
      Namespace.url.value,
      jsonEncode([account, productId, quantity, initialMessage.trim()]),
    );
    final key = 'agro.chat04.pending.$argumentId';
    return _activeRequests.putIfAbsent(key, () async {
      try {
        return await _submitPending(
          key,
          account,
          productId,
          quantity,
          initialMessage,
        );
      } finally {
        _activeRequests.remove(key);
      }
    });
  }

  Future<ContactRequest> _submitPending(
    String key,
    String account,
    String productId,
    double quantity,
    String initialMessage,
  ) async {
    // Solo se guarda el UUID de reintento, sin almacenar el mensaje privado.
    final journal = SharedPreferencesAsync();
    final cached = await journal.getString(key);
    final requestId = cached ?? const Uuid().v4();
    if (cached == null) await journal.setString(key, requestId);
    if (currentUserId != account) throw StateError('La sesión cambió.');
    final confirmed = await createUnified(
      requestId: requestId,
      productId: productId,
      quantity: quantity,
      initialMessage: initialMessage,
    );
    await journal.remove(key);
    if (currentUserId != account) throw StateError('La sesión cambió.');
    return confirmed;
  }

  /// Envía la consulta orgánica por RPC (ORG-04) conservando el mismo UUID ante reintentos.
  Future<ContactRequest> createOrganicWithRetry({
    required String productId,
    required double quantity,
    required String initialMessage,
  }) {
    if (!_organicEnabled) {
      return Future.error(
        const OrganicOfferException(
          'Las consultas de aprovechamiento orgánico aún no están habilitadas.',
          kind: OrganicErrorKind.unavailable,
        ),
      );
    }
    final account = currentUserId;
    final trimmed = initialMessage.trim();
    final argumentId = const Uuid().v5(
      Namespace.url.value,
      jsonEncode([account, 'organico', productId, quantity, trimmed]),
    );
    final key = 'agro.org04.pending.$argumentId';
    return _activeRequests.putIfAbsent(key, () async {
      try {
        return await _submitOrganicPending(
          key,
          account,
          productId,
          quantity,
          trimmed,
        );
      } finally {
        _activeRequests.remove(key);
      }
    });
  }

  Future<ContactRequest> _submitOrganicPending(
    String key,
    String account,
    String productId,
    double quantity,
    String initialMessage,
  ) async {
    final cached = await _storage.getString(key);
    // Una clave recuperada puede corresponder a una consulta ya creada.
    final createdHere = cached == null || cached.trim().isEmpty;
    final requestId = createdHere ? const Uuid().v4() : cached.trim();
    if (createdHere) await _storage.setString(key, requestId);
    if (currentUserId != account) {
      throw const OrganicOfferException(
        'La sesión orgánica cambió.',
        kind: OrganicErrorKind.unauthorized,
      );
    }
    var submitted = false;
    try {
      final conversationId = await _service.client.rpc(
        'agro_consultar_oferta_organica',
        params: {
          'p_solicitud': requestId,
          'p_producto': productId,
          'p_cantidad': quantity,
          'p_mensaje': initialMessage,
        },
      ) as String;
      // Un fallo posterior al envío solo afecta a la recuperación de la tarjeta.
      submitted = true;
      if (currentUserId != account) {
        throw const OrganicOfferException(
          'La sesión orgánica cambió.',
          kind: OrganicErrorKind.unauthorized,
        );
      }
      _sendPush('contact_request', requestId);
      final row = await _service.client
          .from('chat03_tarjetas_solicitud')
          .select()
          .eq('id_solicitud', requestId)
          .eq('id_conversacion', conversationId)
          .single();
      if (currentUserId != account) {
        throw const OrganicOfferException(
          'La sesión orgánica cambió.',
          kind: OrganicErrorKind.unauthorized,
        );
      }
      final request = ContactRequest.fromMap(row);
      // Solo la tarjeta correspondiente confirma la recuperación de esta intención.
      if (request.id != requestId || request.chatId != conversationId) {
        throw const OrganicOfferException(
          'No se pudo verificar la consulta enviada.',
          kind: OrganicErrorKind.unknown,
          preserveRetryKey: true,
        );
      }
      await _storage.remove(key);
      return request;
    } catch (error) {
      final mapped = OrganicOffersService.mapFailure(error);
      if (createdHere && !submitted && !mapped.preserveRetryKey) {
        await _storage.remove(key);
      }
      throw mapped;
    }
  }

  /// Lee el estado y permisos de una solicitud mediante `agro_contexto_consulta`.
  /// Con el flag desactivado devuelve `null` sin realizar llamadas RPC.
  Future<ConsultationContext?> readOrganicContext(String requestId) async {
    if (!_organicEnabled) return null;
    final account = currentUserId;
    try {
      final result = await _service.client.rpc(
        'agro_contexto_consulta',
        params: {'p_solicitud': requestId},
      );
      if (currentUserId != account) {
        throw const OrganicOfferException(
          'La sesión orgánica cambió.',
          kind: OrganicErrorKind.unauthorized,
        );
      }
      if (result is! Map) {
        throw const OrganicOfferException(
          'Respuesta inesperada al consultar el contexto de la solicitud.',
          kind: OrganicErrorKind.unknown,
        );
      }
      return ConsultationContext.fromMap(Map<String, dynamic>.from(result));
    } catch (error) {
      throw OrganicOffersService.mapFailure(error);
    }
  }

  /// La vista devuelve la tarjeta de la solicitud confirmada por el servidor.
  Future<ContactRequest> createUnified({
    required String requestId,
    required String productId,
    required double quantity,
    required String initialMessage,
  }) async {
    final id = await _service.client.rpc(
      'chat03_enviar_solicitud',
      params: {
        'p_solicitud': requestId,
        'p_producto': productId,
        'p_cantidad': quantity,
        'p_mensaje': initialMessage.trim(),
      },
    ) as String;
    _sendPush('contact_request', requestId);
    final row = await _service.client
        .from('chat03_tarjetas_solicitud')
        .select()
        .eq('id_solicitud', requestId)
        .eq('id_conversacion', id)
        .single();
    return ContactRequest.fromMap(row);
  }

  Future<List<ContactRequest>> unifiedRequests({
    String? conversationId,
    bool includePhotos = false,
  }) async {
    final rows = <Map<String, dynamic>>[];
    const size = 250;
    for (var offset = 0; ; offset += size) {
      final query = _service.client.from('chat03_tarjetas_solicitud').select();
      final scoped = conversationId == null
          ? query
          : query.eq('id_conversacion', conversationId);
      final page = await scoped
          .order('created_at', ascending: false)
          .order('id_solicitud')
          .range(offset, offset + size - 1);
      rows.addAll(page);
      if (page.length < size) break;
    }
    final photos = <String, String>{};
    final productIds = rows
        .map((row) => row['id_producto'] as String)
        .toSet()
        .toList();
    if (includePhotos && productIds.isNotEmpty) {
      // Las fotos siguen las políticas del catálogo. El contexto de la tarjeta es persistido.
      for (var offset = 0; offset < productIds.length; offset += size) {
        final group = productIds.skip(offset).take(size).toList();
        try {
          final products = await _service.client
              .from('productos')
              .select('id_producto,fotografias_producto(url_fotografia)')
              .inFilter('id_producto', group);
          for (final product in products) {
            final photo =
                (product['fotografias_producto'] as List?)?.firstOrNull;
            final url = photo is Map ? photo['url_fotografia'] : null;
            if (url is String && url.isNotEmpty) {
              photos[product['id_producto'] as String] = url;
            }
          }
        } on PostgrestException {
          // El nombre y los demás datos históricos están en la solicitud.
        }
      }
    }
    return [
      for (final row in rows)
        ContactRequest.fromMap({
          ...row,
          'foto_url': photos[row['id_producto']],
        }),
    ];
  }

  /// Registra la consulta y solicita una notificacion al destinatario.
  Future<ContactRequest> create({
    required String productId,
    required double quantity,
    required String initialMessage,
  }) async {
    if (unifiedChatEnabled) {
      return createWithRetry(
        productId: productId,
        quantity: quantity,
        initialMessage: initialMessage,
      );
    }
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
        .from(
          unifiedChatEnabled
              ? 'chat03_tarjetas_solicitud'
              : 'solicitudes_contacto',
        )
        .select(unifiedChatEnabled ? '*' : _select)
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
      unifiedChatEnabled
          ? 'chat03_responder_solicitud'
          : 'respond_to_contact_request',
      params: {'p_solicitud': requestId, 'p_aceptar': accept},
    );
    _sendPush('contact_response', requestId);
    return result as String?;
  }

  void _sendPush(String eventType, String referenceId) {
    unawaited(_invokePush(eventType, referenceId));
  }

  /// Resuelve avisos antiguos mediante la solicitud visible bajo RLS.
  Future<String?> conversationForRequest(String id) async {
    final row = await _service.client
        .from('chat03_tarjetas_solicitud')
        .select('id_conversacion')
        .eq('id_solicitud', id)
        .maybeSingle();
    return row?['id_conversacion'] as String?;
  }

  /// Intenta enviar una notificacion sin revertir la solicitud guardada.
  Future<void> _invokePush(String eventType, String referenceId) async {
    try {
      await _service.client.functions.invoke(
        'send-push',
        body: {
          'event_type': eventType,
          'reference_id': referenceId,
          if (unifiedChatEnabled) 'contract': 'chat05',
        },
      );
    } catch (_) {
      // El guardado de la solicitud no depende del servicio push.
    }
  }
}
