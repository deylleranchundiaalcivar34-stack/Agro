import '../../../../core/network/marketplace_revision.dart';

import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../models/direct_purchase.dart';

/// Resultado del contacto, separado de cualquier propuesta comercial.
class PurchaseContact {
  const PurchaseContact({this.chatId, this.pending = false});

  final String? chatId;
  final bool pending;
}

class PurchaseFailure implements Exception {
  const PurchaseFailure(
    this.message, {
    this.definitive = false,
    this.refresh = false,
    this.noReceipt = false,
  });
  final String message;
  final bool definitive;
  final bool refresh;
  final bool noReceipt;
}

typedef PurchaseRpc = Future<dynamic> Function(String, Map<String, dynamic>);

/// Solo reutiliza conversaciones visibles por RLS. Nunca inicia un chat.
class DirectPurchaseService {
  DirectPurchaseService(SupabaseService service)
    : _service = service,
      _rpc = ((name, args) async => service.client.rpc(name, params: args));

  DirectPurchaseService.withRpc(this._rpc) : _service = null;

  final SupabaseService? _service;
  final PurchaseRpc _rpc;

  Future<PurchaseContact> contact(String productId, String account) async {
    final service = _service!;
    if (service.currentUser?.id != account) {
      throw const PurchaseFailure('La sesión comercial cambió.');
    }
    final chat = await service.client
        .from('chats_negociacion')
        .select('id_chat')
        .eq('id_producto', productId)
        .eq('id_comprador', account)
        .maybeSingle();
    if (chat != null) return PurchaseContact(chatId: chat['id_chat'] as String);
    if (service.currentUser?.id != account) {
      throw const PurchaseFailure('La sesión comercial cambió.');
    }
    final pending = await service.client
        .from('solicitudes_contacto')
        .select('id_solicitud')
        .eq('id_producto', productId)
        .eq('id_comprador', account)
        .eq('estado_solicitud', 'pendiente')
        .limit(1)
        .maybeSingle();
    return PurchaseContact(pending: pending != null);
  }

  Future<CommercialReceipt> submit(DirectPurchaseAttempt attempt) async {
    if (!attempt.usesV2) {
      throw const PurchaseFailure(
        'El intento legado solo admite consulta de recibo.',
      );
    }
    if (_service != null && _service.currentUser?.id != attempt.account) {
      throw const PurchaseFailure('La sesión comercial cambió.');
    }
    try {
      final response = await _rpc(
        'agro_operar_negociacion_v2',
        attempt.commercialArguments,
      );
      final receipt = CommercialReceipt.fromMap(
        response as Map<String, dynamic>,
      );
      MarketplaceRevision.invalidate();
      return receipt;
    } on PostgrestException catch (failure) {
      if (failure.code == 'P0001' &&
          failure.details == 'precio_publicado_cambio') {
        throw const PurchaseFailure(
          'Cambió el precio publicado. Revisa el nuevo importe y confirma otra vez.',
          definitive: true,
          refresh: true,
          noReceipt: true,
        );
      }
      if (failure.code == 'P0001' &&
          (failure.details == 'condiciones_comerciales_cambio' ||
              failure.details == 'version_comercial_cambio')) {
        throw const PurchaseFailure(
          'La versión o las condiciones cambiaron. Revisa la información y confirma otra vez.',
          definitive: true,
          refresh: true,
          noReceipt: true,
        );
      }
      throw switch (failure.code) {
        'PGRST202' || '42883' => const PurchaseFailure(
          'Las solicitudes de compra todavía no están disponibles en este servidor.',
          definitive: true,
        ),
        '42501' || 'PGRST301' || 'PGRST303' => const PurchaseFailure(
          'La sesión o la conversación ya no autorizan esta solicitud.',
          definitive: true,
          refresh: true,
        ),
        '23514' => const PurchaseFailure(
          'Ya no hay cantidad suficiente o el producto cambió de fase, unidad o visibilidad.',
          definitive: true,
          refresh: true,
        ),
        '22023' => const PurchaseFailure(
          'Revisa la cantidad y las condiciones vigentes antes de solicitar la compra.',
          definitive: true,
          refresh: true,
        ),
        '23505' => const PurchaseFailure(
          'Hay un conflicto con la clave original. El intento queda guardado.',
        ),
        _ => const PurchaseFailure(
          'No se pudo confirmar la solicitud. Conserva el intento original.',
        ),
      };
    } on http.ClientException {
      throw const PurchaseFailure(
        'No se pudo conectar. Reintenta con la solicitud guardada.',
      );
    } on TimeoutException {
      throw const PurchaseFailure(
        'No llegó la respuesta. Reintenta con la solicitud guardada.',
      );
    }
  }

  // Consultar un recibo jamás reenvía la operación, incluso si el UUID está ausente.
  Future<CommercialReceiptCheck> checkReceipt(
    DirectPurchaseAttempt attempt,
  ) async {
    if (_service != null && _service.currentUser?.id != attempt.account) {
      throw const PurchaseFailure('La sesión comercial cambió.');
    }
    final response = await _rpc(
      'agro_consultar_recibo_comercial',
      attempt.commercialArguments,
    ) as Map<String, dynamic>;
    return switch (response['estado']) {
      'ausente' => const CommercialReceiptCheck(CommercialReceiptStatus.absent),
      'conflicto' => const CommercialReceiptCheck(
        CommercialReceiptStatus.conflict,
      ),
      'confirmado' => CommercialReceiptCheck(
        CommercialReceiptStatus.confirmed,
        CommercialReceipt.fromMap(response['recibo'] as Map<String, dynamic>),
      ),
      _ => throw const FormatException('Recibo comercial inválido.'),
    };
  }

  Future<CommercialNegotiation> read(String id) async {
    final response = await _rpc('agro_consultar_negociacion', {
      'p_negociacion': id,
    });
    return CommercialNegotiation.fromMap(response as Map<String, dynamic>);
  }

  // El cursor compuesto conserva el orden del servidor y evita duplicar negociaciones.
  Future<List<CommercialNegotiation>> readChat(
    String chatId,
    bool Function() active,
  ) async {
    final ids = <String>{};
    Map<String, dynamic>? cursor;
    final cursors = <(String, String)>{};
    do {
      if (!active()) return const [];
      final page = await _rpc('agro_listar_negociaciones_chat', {
        'p_chat': chatId,
        if (cursor != null) 'p_antes_fecha': cursor['fecha'],
        if (cursor != null) 'p_antes_id': cursor['id'],
      }) as Map<String, dynamic>;
      if (!active()) return const [];
      for (final row in page['negociaciones'] as List) {
        ids.add(row['id_negociacion'] as String);
      }
      cursor = page['cursor'] as Map<String, dynamic>?;
      if (cursor != null &&
          !cursors.add((cursor['fecha'] as String, cursor['id'] as String))) {
        throw const FormatException('Cursor comercial repetido.');
      }
    } while (cursor != null);
    final deals = <CommercialNegotiation>[];
    for (final id in ids) {
      if (!active()) return const [];
      final deal = await read(id);
      if (!active()) return const [];
      if (deal.id != id || deal.chatId != chatId) {
        throw const FormatException('Negociación de otra conversación.');
      }
      deals.add(deal);
    }
    return deals;
  }
}
