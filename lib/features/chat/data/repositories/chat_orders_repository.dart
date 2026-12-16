import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/network/marketplace_revision.dart';
import '../../../../core/network/supabase_service.dart';
import 'chat_realtime.dart';

/// Lee la proyección autorizada y guarda el intento antes de escribir.
class ChatOrdersRepository {
  ChatOrdersRepository(this.service, {SharedPreferencesAsync? storage})
    : _storage = storage ?? SharedPreferencesAsync();

  final SupabaseService service;
  final SharedPreferencesAsync _storage;
  static final _sending = <String>{};

  String _slot(String account, String deal) => 'agro.ped01.$account.$deal';

  void _requireAccount(String account) {
    if (service.currentUser?.id != account) {
      throw StateError('La sesión cambió.');
    }
  }

  Future<Map<String, dynamic>> read(String account, String deal) async {
    _requireAccount(account);
    final row = await service.client.rpc(
      'agro_consultar_pedido_acuerdo',
      params: {'p_negociacion': deal},
    );
    _requireAccount(account);
    return Map<String, dynamic>.from(row as Map);
  }

  Stream<Map<String, dynamic>> watch(String account, String deal) =>
      liveChatSnapshots(
        ChatRealtime.changes(service, account),
        () => read(account, deal),
      );

  Future<Map<String, dynamic>?> pending(String account, String deal) async {
    _requireAccount(account);
    final raw = await _storage.getString(_slot(account, deal));
    _requireAccount(account);
    return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>?> _receipt(
    String account,
    String deal,
    Object? key,
  ) async {
    _requireAccount(account);
    final row = await service.client.rpc(
      'agro_consultar_recibo_pedido',
      params: {'p_negociacion': deal, 'p_clave': key},
    );
    _requireAccount(account);
    final receipt = Map<String, dynamic>.from(row as Map);
    return receipt['estado_recibo'] == 'ausente' ? null : receipt;
  }

  Future<Map<String, dynamic>?> recover(String account, String deal) =>
      _operate(account, deal, retry: false);

  Future<Map<String, dynamic>?> retry(String account, String deal) =>
      _operate(account, deal, retry: true);

  Future<Map<String, dynamic>?> submit(
    String account,
    String deal,
    String rpc,
    Map<String, Object?> arguments,
  ) => _operate(account, deal, rpc: rpc, arguments: arguments, retry: false);

  Future<Map<String, dynamic>?> _operate(
    String account,
    String deal, {
    String? rpc,
    Map<String, Object?>? arguments,
    required bool retry,
  }) async {
    _requireAccount(account);
    final slot = _slot(account, deal);
    if (!_sending.add(slot)) {
      throw StateError('Ya se está procesando el pedido.');
    }
    try {
      final saved = await pending(account, deal);
      if (saved != null) {
        final args = Map<String, dynamic>.from(saved['args'] as Map);
        final receipt = await _receipt(account, deal, args['p_clave']);
        if (receipt != null) {
          // La recuperación también puede confirmar un cambio de saldo.
          MarketplaceRevision.invalidate();
          await _storage.remove(slot);
          return receipt;
        }
        if (retry) {
          return await _send(account, slot, saved['rpc'] as String, args);
        }
        return null;
      }
      if (rpc == null) return null;
      final args = {...arguments!, 'p_clave': const Uuid().v4()};
      await _storage.setString(slot, jsonEncode({'rpc': rpc, 'args': args}));
      return await _send(account, slot, rpc, args);
    } finally {
      _sending.remove(slot);
    }
  }

  Future<Map<String, dynamic>> _send(
    String account,
    String slot,
    String rpc,
    Map<String, Object?> args,
  ) async {
    _requireAccount(account);
    if (rpc != 'agro_confirmar_pedido' && rpc != 'agro_operar_pedido') {
      throw StateError('La operación local no corresponde a un pedido.');
    }
    final Map<String, dynamic> result;
    try {
      result = Map<String, dynamic>.from(
        await service.client.rpc(rpc, params: args) as Map,
      );
    } on PostgrestException catch (error) {
      // Estos rechazos de HAB-02.2 ocurren antes de reservar y son definitivos.
      final inventoryRejected =
          error.code == '55000' &&
          (error.details == 'inventario_sin_apertura' ||
              error.details == 'inventario_no_conciliado');
      if (inventoryRejected ||
          const {
            '40001',
            '42501',
            '22023',
            '23505',
            '23514',
            'PGRST202',
            '42883',
          }.contains(error.code)) {
        await _storage.remove(slot);
      }
      rethrow;
    }
    MarketplaceRevision.invalidate();
    await _storage.remove(slot);
    _requireAccount(account);
    return result;
  }
}
