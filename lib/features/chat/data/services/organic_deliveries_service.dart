import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/module_controls.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/organic_offer.dart'
    show organicDeliveriesEnabled;
import '../models/organic_delivery.dart';

/// Servicio RPC exclusivo para entregas orgánicas (ORG-07).
/// Nunca consulta ni modifica inventario, pedidos, reservas ni precios comerciales.
class OrganicDeliveriesService {
  OrganicDeliveriesService(
    this._supabase, {
    bool? enabledOverride,
    this.timeout = const Duration(seconds: 18),
  }) : _enabled = enabledOverride ?? organicDeliveriesEnabled;

  final SupabaseService _supabase;
  final bool _enabled;
  final Duration timeout;

  bool get isEnabled => _enabled;

  void _requireEnabled() {
    if (!_enabled) {
      throw const OrganicDeliveryException(
        'Las entregas de aprovechamiento orgánico aún no están habilitadas.',
        kind: OrganicDeliveryErrorKind.unavailable,
      );
    }
  }

  void _requireAccount(String account, {bool submitted = false}) {
    if (_supabase.currentUser?.id != account) {
      throw OrganicDeliveryException(
        'La sesión orgánica cambió o no está activa.',
        kind: OrganicDeliveryErrorKind.unauthorized,
        preserveRetryKey: submitted,
      );
    }
  }

  Future<dynamic> _rpc(
    String account,
    String fn,
    Map<String, dynamic> params, {
    bool write = false,
  }) async {
    _requireEnabled();
    _requireAccount(account);
    try {
      final result = await _supabase.client
          .rpc(fn, params: params)
          .timeout(timeout);
      _requireAccount(account, submitted: write);
      return result;
    } on OrganicDeliveryException {
      rethrow;
    } catch (error) {
      throw mapFailure(error);
    }
  }

  /// Lista las entregas orgánicas de una conversación (incluidas pendientes e históricas).
  Future<List<OrganicDelivery>> listDeliveries(
    String account, {
    required String conversationId,
    String? requestId,
  }) async {
    final response = await _rpc(account, 'agro_listar_entregas_organicas', {
      'p_conversacion': conversationId,
      'p_solicitud': requestId,
    });
    if (response is! List) {
      throw const OrganicDeliveryException(
        'Respuesta inesperada al consultar entregas orgánicas.',
        kind: OrganicDeliveryErrorKind.unknown,
      );
    }
    return response
        .whereType<Map>()
        .map((row) => OrganicDelivery.fromMap(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  /// El productor registra una entrega orgánica apartando saldo inmediatamente.
  Future<OrganicDelivery> registerDelivery(
    String account, {
    required String requestId,
    required String key,
    required double quantity,
    String? observation,
  }) async {
    final trimmedObs = observation?.trim();
    final response = await _rpc(
      account,
      'agro_organico_entrega_operar',
      {
        'p_accion': 'registrar',
        'p_referencia': requestId,
        'p_clave': key,
        'p_revision': null,
        'p_cantidad': quantity,
        'p_observacion': (trimmedObs == null || trimmedObs.isEmpty)
            ? null
            : trimmedObs,
      },
      write: true,
    );
    if (response is! Map || response['id_entrega'] == null) {
      throw const OrganicDeliveryException(
        'Respuesta inesperada al registrar la entrega orgánica.',
        kind: OrganicDeliveryErrorKind.unknown,
        preserveRetryKey: true,
      );
    }
    return OrganicDelivery.fromMap(Map<String, dynamic>.from(response));
  }

  /// El receptor confirma la recepción física de una entrega pendiente.
  Future<OrganicDelivery> confirmDelivery(
    String account, {
    required String deliveryId,
    required String key,
    required int revision,
  }) async {
    final response = await _rpc(
      account,
      'agro_organico_entrega_operar',
      {
        'p_accion': 'confirmar',
        'p_referencia': deliveryId,
        'p_clave': key,
        'p_revision': revision,
        'p_cantidad': null,
        'p_observacion': null,
      },
      write: true,
    );
    if (response is! Map || response['id_entrega'] == null) {
      throw const OrganicDeliveryException(
        'Respuesta inesperada al confirmar la recepción orgánica.',
        kind: OrganicDeliveryErrorKind.unknown,
        preserveRetryKey: true,
      );
    }
    return OrganicDelivery.fromMap(Map<String, dynamic>.from(response));
  }

  /// Productor o receptor cancela una entrega pendiente liberando la disponibilidad.
  Future<OrganicDelivery> cancelDelivery(
    String account, {
    required String deliveryId,
    required String key,
    required int revision,
    String? reason,
  }) async {
    final trimmedReason = reason?.trim();
    final response = await _rpc(
      account,
      'agro_organico_entrega_operar',
      {
        'p_accion': 'cancelar',
        'p_referencia': deliveryId,
        'p_clave': key,
        'p_revision': revision,
        'p_cantidad': null,
        'p_observacion': (trimmedReason == null || trimmedReason.isEmpty)
            ? null
            : trimmedReason,
      },
      write: true,
    );
    if (response is! Map || response['id_entrega'] == null) {
      throw const OrganicDeliveryException(
        'Respuesta inesperada al cancelar la entrega orgánica.',
        kind: OrganicDeliveryErrorKind.unknown,
        preserveRetryKey: true,
      );
    }
    return OrganicDelivery.fromMap(Map<String, dynamic>.from(response));
  }

  static OrganicDeliveryException mapFailure(Object error) {
    if (error is OrganicDeliveryException) return error;
    if (error is TimeoutException ||
        error is SocketException ||
        error is http.ClientException) {
      return const OrganicDeliveryException(
        'Error de conexión. Conserva tu intento e inténtalo nuevamente.',
        kind: OrganicDeliveryErrorKind.network,
        preserveRetryKey: true,
      );
    }
    if (error is PostgrestException) {
      if (ModuleControls.organicDeliveriesDisabled(error)) {
        return OrganicDeliveryException(
          ModuleControls.organicDeliveriesMessage,
          kind: OrganicDeliveryErrorKind.unavailable,
          code: error.code,
        );
      }
      if (ModuleControls.organicOffersDisabled(error)) {
        return OrganicDeliveryException(
          ModuleControls.organicMessage,
          kind: OrganicDeliveryErrorKind.unavailable,
          code: error.code,
        );
      }
      final code = error.code;
      final serverMessage = error.message.toLowerCase();
      return switch (code) {
        'PGRST202' || '42883' => OrganicDeliveryException(
          'Las entregas orgánicas aún no están disponibles en el servidor.',
          kind: OrganicDeliveryErrorKind.unavailable,
          code: code,
        ),
        '42501' || 'PGRST301' || 'PGRST303' => OrganicDeliveryException(
          'No tienes autorización para realizar esta acción sobre la entrega orgánica.',
          kind: OrganicDeliveryErrorKind.unauthorized,
          code: code,
        ),
        '40001' => OrganicDeliveryException(
          'La entrega cambió antes de aplicarse tu acción. Actualiza el chat e inténtalo nuevamente.',
          kind: OrganicDeliveryErrorKind.revisionConflict,
          code: code,
        ),
        'P0001' => OrganicDeliveryException(
          'Esta entrega orgánica ya fue confirmada o cancelada.',
          kind: OrganicDeliveryErrorKind.alreadyResolved,
          code: code,
        ),
        '23505' => OrganicDeliveryException(
          'La clave de operación ya fue utilizada con otros datos.',
          kind: OrganicDeliveryErrorKind.duplicateKey,
          code: code,
        ),
        '23514' => OrganicDeliveryException(
          serverMessage.contains('supera la disponibilidad')
              ? 'La cantidad supera la disponibilidad orgánica vigente.'
              : serverMessage.contains('ciclo')
              ? 'La oferta orgánica ya no está vigente en este ciclo.'
              : 'El lote ya no admite entregas orgánicas en este estado.',
          kind: OrganicDeliveryErrorKind.validation,
          code: code,
        ),
        '22023' => OrganicDeliveryException(
          serverMessage.contains('enteras')
              ? 'Las cantidades en unidades deben ser números enteros.'
              : 'Revisa los datos de la entrega orgánica antes de continuar.',
          kind: OrganicDeliveryErrorKind.validation,
          code: code,
        ),
        _ => OrganicDeliveryException(
          'No se pudo completar la operación sobre la entrega orgánica.',
          kind: OrganicDeliveryErrorKind.unknown,
          code: code,
          preserveRetryKey: true,
        ),
      };
    }
    return const OrganicDeliveryException(
      'No se pudo completar la operación sobre la entrega orgánica.',
      kind: OrganicDeliveryErrorKind.unknown,
      preserveRetryKey: true,
    );
  }
}
