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
  UnifiedNegotiationsRepository(this.service, {SharedPreferencesAsync? storage})
    : _storageOverride = storage;

  final SupabaseService service;
  final SharedPreferencesAsync? _storageOverride;
  SharedPreferencesAsync get _storage =>
      _storageOverride ?? SharedPreferencesAsync();

  Stream<UnifiedNegotiationsSnapshot> watch(
    String account,
    String requestId, {
    Stream<void>? changes,
  }) => liveChatSnapshots(
    changes ?? ChatRealtime.changes(service, account),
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

  static final _sending = <String>{};

  String _slot(String account, String request) =>
      'agro.neg01.operation.$account.$request';

  /// Recupera solo datos del diario de la solicitud y sesión actuales.
  Future<Map<String, Object?>?> pending(String account, String request) async {
    _requireAccount(account);
    final raw = await _storage.getString(
      _slot(account, request),
    );
    _requireAccount(account);
    if (raw == null) return null;
    final record = jsonDecode(raw) as Map<String, dynamic>;
    final args = Map<String, Object?>.from(record['args'] as Map);
    if (args['p_solicitud'] != request || record['key'] is! String) {
      throw const FormatException('Intento de negociación inválido.');
    }
    return args;
  }

  Future<void> send(String account, Map<String, Object?> arguments) async {
    _requireAccount(account);
    final request = arguments['p_solicitud'] as String;
    final slot = _slot(account, request);
    if (!_sending.add(slot)) {
      throw StateError('Ya se está procesando la propuesta.');
    }
    final storage = _storage;
    var firstAttempt = false;
    try {
      // Si ya existía la huella de una versión anterior, conserva su clave.
      final digest = const Uuid().v5(
        Namespace.url.value,
        jsonEncode([account, arguments]),
      );
      final previousKey = 'agro.neg01.pending.$digest';
      final raw = await storage.getString(slot);
      final saved = raw == null
          ? null
          : jsonDecode(raw) as Map<String, dynamic>;
      if (saved != null && jsonEncode(saved['args']) != jsonEncode(arguments)) {
        throw StateError('Recupera la propuesta pendiente antes de continuar.');
      }
      final attempt =
          saved?['key'] as String? ??
          await storage.getString(previousKey) ??
          const Uuid().v4();
      _requireAccount(account);
      if (saved == null) {
        await storage.setString(
          slot,
          jsonEncode({'key': attempt, 'args': arguments}),
        );
        firstAttempt = true;
      }
      _requireAccount(account);
      await service.client.rpc(
        'neg01_operar',
        params: {...arguments, 'p_clave': attempt},
      );
      MarketplaceRevision.invalidate();
      unawaited(sendCommercialPush(service, account, 'negotiation', attempt));
      try {
        await storage.remove(previousKey);
        await storage.remove(slot);
      } on Exception {
        // Conserva el intento si la limpieza falla.
      }
    } on PostgrestException catch (e) {
      // Una denegación al verificar un intento previo no demuestra que nunca se confirmó.
      if (firstAttempt &&
          const {
            'PGRST202',
            '42883',
            '42501',
            'P0001',
            '23514',
            '22023',
            '23505',
          }.contains(e.code)) {
        try {
          await storage.remove(slot);
        } on Exception {
          // Conserva el intento si la limpieza falla.
        }
      }
      rethrow;
    } finally {
      _sending.remove(slot);
    }
  }
}
