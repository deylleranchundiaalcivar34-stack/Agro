import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/module_controls.dart';
import '../../../../core/network/supabase_service.dart';
import '../models/organic_offer.dart';

/// Servicio RPC para ofertas de aprovechamiento orgánico (ORG-03).
/// No consulta tablas privadas ni escribe directamente en `public.productos`.
class OrganicOffersService {
  OrganicOffersService(
    this._supabase, {
    bool? enabledOverride,
    this.timeout = const Duration(seconds: 18),
  }) : _enabled = enabledOverride ?? organicOffersEnabled;

  final SupabaseService _supabase;
  final bool _enabled;
  final Duration timeout;

  bool get isEnabled => _enabled;

  void _requireEnabled() {
    if (!_enabled) {
      throw const OrganicOfferException(
        'Las ofertas de aprovechamiento orgánico aún no están habilitadas.',
        kind: OrganicErrorKind.unavailable,
      );
    }
  }

  void _requireAccount(String account, {bool submitted = false}) {
    if (_supabase.currentUser?.id != account) {
      throw OrganicOfferException(
        'La sesión orgánica cambió o no está activa.',
        kind: OrganicErrorKind.unauthorized,
        preserveRetryKey: submitted,
      );
    }
  }

  Future<dynamic> _rpc(
    String account,
    String fn,
    Map<String, dynamic> params,
  ) async {
    _requireEnabled();
    _requireAccount(account);
    try {
      final result = await _supabase.client
          .rpc(fn, params: params)
          .timeout(timeout);
      // Una sesión distinta tras la respuesta no descarta una escritura confirmada.
      _requireAccount(account, submitted: true);
      return result;
    } on OrganicOfferException {
      rethrow;
    } catch (error) {
      throw mapFailure(error);
    }
  }

  /// Lista paginada de ofertas orgánicas activas ajenas al titular actual.
  Future<List<OrganicOffer>> listOffers(
    String account, {
    String? afterProductId,
    int limit = 20,
  }) async {
    if (limit < 1 || limit > 50) {
      throw const OrganicOfferException(
        'El límite de ofertas debe estar entre 1 y 50.',
        kind: OrganicErrorKind.validation,
      );
    }
    final response = await _rpc(account, 'agro_listar_ofertas_organicas', {
      'p_despues': afterProductId,
      'p_limite': limit,
    });
    if (response is! List) {
      throw const OrganicOfferException(
        'Respuesta inesperada al listar ofertas orgánicas.',
        kind: OrganicErrorKind.unknown,
      );
    }
    return response
        .map((row) => OrganicOffer.fromMap(Map<String, dynamic>.from(row as Map)))
        .toList(growable: false);
  }

  /// Consulta el estado y saldo orgánico acreditado de un lote propio.
  Future<OrganicAvailability> readMyAvailability(
    String account,
    String productId,
  ) async {
    final response = await _rpc(
      account,
      'agro_consultar_mi_disponibilidad_organica',
      {'p_producto': productId},
    );
    if (response is! Map) {
      throw const OrganicOfferException(
        'Respuesta inesperada al consultar disponibilidad orgánica.',
        kind: OrganicErrorKind.unknown,
      );
    }
    return OrganicAvailability.fromMap(Map<String, dynamic>.from(response));
  }

  /// Registra la confirmación física inicial para lotes históricos sin libro.
  Future<OrganicAvailability> reconcileHistorical(
    String account, {
    required String productId,
    required String key,
    required int revision,
    required double quantity,
  }) async {
    final response = await _rpc(
      account,
      'agro_conciliar_organico_historico',
      {
        'p_producto': productId,
        'p_clave': key,
        'p_revision': revision,
        'p_cantidad': quantity,
      },
    );
    if (response is! Map || response['id_producto'] != productId) {
      throw const OrganicOfferException(
        'Respuesta inesperada al conciliar el lote orgánico.',
        preserveRetryKey: true,
        kind: OrganicErrorKind.unknown,
      );
    }
    return OrganicAvailability.fromMap(Map<String, dynamic>.from(response));
  }

  /// Activa una oferta de aprovechamiento orgánico sobre un lote propio acreditado.
  Future<OrganicAvailability> offer(
    String account, {
    required String productId,
    required String key,
    required int revision,
  }) async {
    final response = await _rpc(account, 'agro_ofrecer_organico', {
      'p_producto': productId,
      'p_clave': key,
      'p_revision': revision,
    });
    if (response is! Map || response['id_producto'] != productId) {
      throw const OrganicOfferException(
        'Respuesta inesperada al activar la oferta orgánica.',
        preserveRetryKey: true,
        kind: OrganicErrorKind.unknown,
      );
    }
    return OrganicAvailability.fromMap(Map<String, dynamic>.from(response));
  }

  /// Retira una oferta orgánica sin borrar el producto ni alterar historial.
  Future<OrganicAvailability> withdraw(
    String account, {
    required String productId,
    required String key,
    required int revision,
  }) async {
    final response = await _rpc(account, 'agro_retirar_oferta_organica', {
      'p_producto': productId,
      'p_clave': key,
      'p_revision': revision,
    });
    if (response is! Map || response['id_producto'] != productId) {
      throw const OrganicOfferException(
        'Respuesta inesperada al retirar la oferta orgánica.',
        preserveRetryKey: true,
        kind: OrganicErrorKind.unknown,
      );
    }
    return OrganicAvailability.fromMap(Map<String, dynamic>.from(response));
  }

  /// Mapeo compartido de errores SQLSTATE, PostgREST y transporte para ORG-03/04.
  static OrganicOfferException mapFailure(Object error) {
    if (error is OrganicOfferException) return error;
    if (error is TimeoutException ||
        error is SocketException ||
        error is http.ClientException) {
      return const OrganicOfferException(
        'Error de conexión. Conserva tu intento e inténtalo nuevamente.',
        kind: OrganicErrorKind.network,
        preserveRetryKey: true,
      );
    }
    if (error is PostgrestException) {
      // El control rechaza esta llamada antes de ejecutar la escritura.
      if (ModuleControls.organicOffersDisabled(error)) {
        return OrganicOfferException(
          ModuleControls.organicMessage,
          kind: OrganicErrorKind.unavailable,
          code: error.code,
        );
      }
      final code = error.code;
      final serverMessage = error.message.toLowerCase();
      return switch (code) {
        'PGRST202' || '42883' => OrganicOfferException(
          'Esta funcionalidad orgánica aún no está disponible en el servidor.',
          kind: OrganicErrorKind.unavailable,
          code: code,
        ),
        '42501' || 'PGRST301' || 'PGRST303' => OrganicOfferException(
          serverMessage.contains('oferta no disponible')
              ? 'Esta oferta orgánica ya no está disponible.'
              : 'No tienes autorización para realizar esta operación orgánica.',
          kind: OrganicErrorKind.unauthorized,
          code: code,
        ),
        '40001' => OrganicOfferException(
          'La disponibilidad del lote cambió. Actualiza la vista e inténtalo nuevamente.',
          kind: OrganicErrorKind.revisionConflict,
          code: code,
        ),
        '23505' => OrganicOfferException(
          'Ya tienes una consulta vigente sobre esta oferta orgánica.',
          kind: OrganicErrorKind.duplicateCycle,
          code: code,
        ),
        '22023' || '23514' => OrganicOfferException(
          serverMessage.contains('clave')
              ? 'La clave de operación ya fue utilizada con otros parámetros.'
              : 'Los datos o la disponibilidad orgánica no son válidos para esta operación.',
          kind: OrganicErrorKind.validation,
          code: code,
        ),
        _ => OrganicOfferException(
          'No se pudo completar la operación orgánica.',
          kind: OrganicErrorKind.unknown,
          code: code,
          preserveRetryKey: true,
        ),
      };
    }
    return const OrganicOfferException(
      'No se pudo completar la operación orgánica.',
      kind: OrganicErrorKind.unknown,
      preserveRetryKey: true,
    );
  }
}
