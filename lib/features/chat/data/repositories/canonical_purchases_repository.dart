import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/network/marketplace_revision.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/direct_purchase.dart';
import 'chat_realtime.dart';
import 'commercial_push.dart';

/// Reutiliza la propuesta comercial como versión congelada de la compra.
class CanonicalPurchase {
  CanonicalPurchase(Map<String, dynamic> row, this.photo)
    : deal = CommercialNegotiation.fromMap(row),
      buyer = row['id_comprador'] as String,
      producer = row['id_productor'] as String,
      name = row['nombre_producto_publicado'] as String,
      createdAt = DateTime.parse(row['creado_en'] as String);

  final CommercialNegotiation deal;
  final String buyer;
  final String producer;
  final String name;
  final DateTime createdAt;
  final String? photo;

  CommercialProposal get currentProposal =>
      deal.currentProposal ?? deal.proposals.last;

  List<String> actionsFor(String account) {
    if (deal.status != 'pendiente') return const [];
    if (account != producer && account != buyer) return const [];
    final current = deal.proposals
        .where((p) => p.id == deal.currentProposalId)
        .firstOrNull;
    if (current == null || current.status != 'pendiente') return const [];
    if (current.authorId == null) {
      if (current.version > 1) return const [];
      return account == producer
          ? const ['aceptar', 'rechazar']
          : const ['cancelar'];
    }
    if (current.authorId == account) return const ['cancelar'];
    return const ['aceptar', 'rechazar', 'contraofertar'];
  }
}

/// Guarda la operación original antes de escribir y relee el chat al invalidarse.
class CanonicalPurchasesRepository {
  CanonicalPurchasesRepository(this.service);
  final SupabaseService service;
  static final _sending = <String>{};

  String _key(String account, String product) =>
      'agro.comp01.$account.$product';

  void _requireAccount(String account) {
    if (service.currentUser?.id != account) {
      throw StateError('La sesión cambió.');
    }
  }

  Future<Map<String, dynamic>?> pending(String account, String product) async {
    _requireAccount(account);
    final raw = await SharedPreferencesAsync().getString(
      _key(account, product),
    );
    _requireAccount(account);
    return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
  }

  Future<String> submit(
    String account,
    String product, {
    String? quantity,
    String? unit,
    String? seenPrice,
  }) async {
    _requireAccount(account);
    final key = _key(account, product);
    if (!_sending.add(key)) {
      throw StateError('Ya se está enviando la solicitud.');
    }
    final storage = SharedPreferencesAsync();
    var firstAttempt = false;
    try {
      final saved = await pending(account, product);
      if (saved == null &&
          (quantity == null || unit == null || seenPrice == null)) {
        throw StateError('No hay una solicitud guardada.');
      }
      final args =
          saved ??
          <String, dynamic>{
            'p_accion': 'crear',
            'p_referencia': product,
            'p_clave': const Uuid().v4(),
            'p_cantidad': quantity,
            'p_unidad': unit,
            'p_precio_visto': seenPrice,
          };
      if (saved == null) {
        await storage.setString(key, jsonEncode(args));
        firstAttempt = true;
      }
      _requireAccount(account);
      final result =
          await service.client.rpc('comp01_operar', params: args) as Map;
      MarketplaceRevision.invalidate();
      unawaited(
        sendCommercialPush(
          service,
          account,
          'purchase',
          args['p_clave'] as String,
        ),
      );
      await _clear(storage, key);
      _requireAccount(account);
      return result['id_conversacion'] as String;
    } on PostgrestException catch (e) {
      // Una denegación al verificar un intento previo no demuestra que nunca se confirmó.
      if (firstAttempt &&
          const {'22023', '42501', '23514', 'P0001'}.contains(e.code)) {
        await _clear(storage, key);
      }
      rethrow;
    } finally {
      _sending.remove(key);
    }
  }

  Future<void> _clear(SharedPreferencesAsync storage, String key) async {
    try {
      await storage.remove(key);
    } on Exception {
      // La clave original sigue siendo segura para consultar el recibo.
    }
  }

  Future<void> respond(
    String account,
    Object purchase,
    String action, {
    CommercialProposal? proposal,
    Map<String, String>? terms,
    String? quantity,
    String? price,
  }) async {
    _requireAccount(account);
    final explicitVersion = proposal != null;
    if (purchase is CanonicalPurchase) {
      if (!purchase.actionsFor(account).contains(action))
        throw StateError('Operación comercial no autorizada.');
      proposal ??= purchase.currentProposal;
    }
    if (proposal == null) throw StateError('Falta la propuesta vigente.');
    final purchaseId = purchase is CanonicalPurchase
        ? purchase.deal.id
        : purchase as String;
    terms ??= action == 'contraofertar'
        ? {'p_cantidad': quantity!, 'p_precio': price!}
        : null;
    final versioned =
        explicitVersion || proposal.version > 1 || action == 'contraofertar';
    final key = const Uuid().v5(
      Namespace.url.value,
      'comp01:$account:$purchaseId:${proposal.id}:${proposal.version}:$action:${jsonEncode(terms)}',
    );
    await service.client.rpc(
      versioned ? 'comp01_responder_versionado' : 'comp01_operar',
      params: {
        'p_accion': action,
        'p_referencia': purchaseId,
        'p_clave': key,
        if (versioned) 'p_propuesta': proposal.id,
        if (versioned) 'p_version': proposal.version,
        if (terms != null) ...terms,
      },
    );
    MarketplaceRevision.invalidate();
    unawaited(sendCommercialPush(service, account, 'purchase', key));
  }

  Stream<List<CanonicalPurchase>> watch(
    String account,
    String room, {
    Stream<void>? changes,
  }) => liveChatSnapshots(
    changes ?? ChatRealtime.changes(service, account),
    () => read(account, room),
  );

  Future<List<CanonicalPurchase>> read(String account, String room) async {
    _requireAccount(account);
    final rows = <String, Map<String, dynamic>>{};
    final cursors = <(Object?, Object?)>{};
    const limit = 100;
    Map<String, dynamic>? cursor;
    var rpcName = 'comp01_listar_versionado';
    while (true) {
      List<dynamic> rawPage;
      try {
        rawPage = await service.client.rpc(
          rpcName,
          params: {
            'p_conversacion': room,
            'p_limite': limit,
            if (cursor != null) 'p_antes': cursor['creado_en'],
            if (cursor != null) 'p_antes_id': cursor['id_negociacion'],
          },
        ) as List;
      } on PostgrestException catch (error) {
        if (rpcName == 'comp01_listar_versionado' &&
            cursor == null &&
            const {'PGRST202', '42883'}.contains(error.code)) {
          rpcName = 'comp01_listar';
          continue;
        }
        rethrow;
      }
      final page = rawPage.cast<Map<String, dynamic>>();
      _requireAccount(account);
      for (final row in page) {
        rows[row['id_negociacion'] as String] = row;
      }
      if (page.length < limit) break;
      cursor = page.last;
      if (!cursors.add((cursor['creado_en'], cursor['id_negociacion']))) {
        throw const FormatException('Cursor de compras repetido.');
      }
    }
    final photos = <String, String>{};
    final ids = rows.values
        .map((row) => row['id_producto'] as String)
        .toSet()
        .toList();
    // Las fotos se leen con los permisos del catálogo, sin ampliar la visibilidad.
    for (var offset = 0; offset < ids.length; offset += limit) {
      try {
        final products = await service.client
            .from('productos')
            .select('id_producto,fotografias_producto(url_fotografia)')
            .inFilter('id_producto', ids.skip(offset).take(limit).toList());
        for (final product in products) {
          final photo = (product['fotografias_producto'] as List?)?.firstOrNull;
          if (photo is Map && photo['url_fotografia'] is String) {
            photos[product['id_producto'] as String] =
                photo['url_fotografia'] as String;
          }
        }
      } on PostgrestException {
        // La tarjeta conserva los datos comerciales aunque falte la foto.
      }
    }
    _requireAccount(account);
    return rows.values
        .map((row) => CanonicalPurchase(row, photos[row['id_producto']]))
        .toList();
  }
}
