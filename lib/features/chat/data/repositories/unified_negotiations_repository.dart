import '../../../../core/network/marketplace_revision.dart';

import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/direct_purchase.dart';
import 'chat_realtime.dart';
import 'commercial_push.dart';

class UnifiedNegotiationsSnapshot {
  UnifiedNegotiationsSnapshot.fromMap(Map<String, dynamic> row)
    : canOffer = row['puede_ofertar'] == true,
      unit = row['unidad'] as String?,
      phase = row['fase'] as String?,
      negotiations = (row['negociaciones'] as List)
          .cast<Map<String, dynamic>>()
          .map(CommercialNegotiation.fromMap)
          .toList();

  final bool canOffer;
  final String? unit;
  final String? phase;
  final List<CommercialNegotiation> negotiations;
}

/// Lee por solicitud y reintenta la misma operación con la misma clave.
class UnifiedNegotiationsRepository {
  UnifiedNegotiationsRepository(this.service);

  final SupabaseService service;

  Stream<UnifiedNegotiationsSnapshot> watch(String account, String requestId) =>
      liveChatSnapshots(
        ChatRealtime.changes(service, account),
        () => read(account, requestId),
      );

  Future<UnifiedNegotiationsSnapshot> read(
    String account,
    String requestId,
  ) async {
    _requireAccount(account);
    final result = await service.client.rpc(
      'neg01_consultar',
      params: {'p_solicitud': requestId},
    );
    _requireAccount(account);
    return UnifiedNegotiationsSnapshot.fromMap(
      Map<String, dynamic>.from(result as Map),
    );
  }

  void _requireAccount(String account) {
    if (service.currentUser?.id != account) {
      throw StateError('La sesión comercial cambió.');
    }
  }

  Future<void> send(String account, Map<String, Object?> arguments) async {
    _requireAccount(account);
    // Conserva solo la clave local; las condiciones privadas permanecen en el servidor.
    final storage = SharedPreferencesAsync();
    final digest = const Uuid().v5(
      Namespace.url.value,
      jsonEncode([account, arguments]),
    );
    final key = 'agro.neg01.pending.$digest';
    final recorded = await storage.getString(key);
    final attempt = recorded ?? const Uuid().v4();
    if (recorded == null) await storage.setString(key, attempt);
    _requireAccount(account);
    await service.client.rpc(
      'neg01_operar',
      params: {...arguments, 'p_clave': attempt},
    );
    MarketplaceRevision.invalidate();
    unawaited(sendCommercialPush(service, account, 'negotiation', attempt));
    try {
      await storage.remove(key);
    } on Exception {
      // Si falla la limpieza, conservar la clave es más seguro que duplicar el envío.
    }
  }
}
