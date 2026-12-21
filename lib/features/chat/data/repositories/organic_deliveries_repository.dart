import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/network/supabase_service.dart';
import '../models/organic_delivery.dart';
import '../services/organic_deliveries_service.dart';
import 'chat_realtime.dart';

/// Repositorio idempotente y en tiempo real para entregas orgánicas en el chat.
class OrganicDeliveriesRepository {
  OrganicDeliveriesRepository(
    this._supabase, {
    OrganicDeliveriesService? service,
    SharedPreferencesAsync? storage,
    bool? enabledOverride,
  }) : _service =
           service ??
           OrganicDeliveriesService(
             _supabase,
             enabledOverride: enabledOverride,
           ),
       _storageOverride = storage;

  final SupabaseService _supabase;
  final OrganicDeliveriesService _service;
  final SharedPreferencesAsync? _storageOverride;
  static final _inFlight = <String>{};

  SharedPreferencesAsync get _storage =>
      _storageOverride ?? SharedPreferencesAsync();

  bool get isEnabled => _service.isEnabled;

  String get currentUserId =>
      _supabase.currentUser?.id ??
      (throw const OrganicDeliveryException(
        'Inicia sesión para gestionar entregas orgánicas.',
        kind: OrganicDeliveryErrorKind.unauthorized,
      ));

  void _requireAccount(String account, {bool submitted = false}) {
    if (_supabase.currentUser?.id != account) {
      throw OrganicDeliveryException(
        'La sesión orgánica cambió.',
        kind: OrganicDeliveryErrorKind.unauthorized,
        preserveRetryKey: submitted,
      );
    }
  }

  String _journalKey(String account, String scope) =>
      'agro.org07.op.$account.$scope';

  Future<({String key, Map<String, Object?> args})?> pendingOperation(
    String account,
    String scope,
  ) async {
    if (!isEnabled) return null;
    _requireAccount(account);
    final raw = await _storage.getString(_journalKey(account, scope));
    _requireAccount(account);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final key = decoded['key']?.toString() ?? '';
      final args = Map<String, Object?>.from(decoded['args'] as Map);
      if (key.isEmpty) return null;
      return (key: key, args: args);
    } catch (_) {
      await _storage.remove(_journalKey(account, scope));
      return null;
    }
  }

  Stream<List<OrganicDelivery>> watch(
    String account,
    String conversationId, {
    String? requestId,
    Stream<void>? changes,
  }) {
    if (!isEnabled) {
      return Stream<List<OrganicDelivery>>.value(const <OrganicDelivery>[]);
    }
    return liveChatSnapshots(
      changes ?? ChatRealtime.changes(_supabase, account),
      () => list(account, conversationId: conversationId, requestId: requestId),
    );
  }

  Future<List<OrganicDelivery>> list(
    String account, {
    required String conversationId,
    String? requestId,
  }) async {
    if (!isEnabled) return const <OrganicDelivery>[];
    _requireAccount(account);
    final deliveries = await _service.listDeliveries(
      account,
      conversationId: conversationId,
      requestId: requestId,
    );
    if (requestId == null) return deliveries;
    return deliveries
        .where((item) => item.requestId == requestId)
        .toList(growable: false);
  }

  Future<OrganicDelivery> register({
    required String requestId,
    required double quantity,
    String? observation,
  }) async {
    final account = currentUserId;
    final trimmedObs = observation?.trim();
    final args = <String, Object?>{
      'action': 'registrar',
      'requestId': requestId,
      'quantity': double.parse(quantity.toStringAsFixed(2)),
      'observation': (trimmedObs == null || trimmedObs.isEmpty)
          ? null
          : trimmedObs,
    };
    return _runIdempotent(
      account: account,
      scope: 'reg.$requestId',
      args: args,
      call: (key) => _service.registerDelivery(
        account,
        requestId: requestId,
        key: key,
        quantity: quantity,
        observation: trimmedObs,
      ),
    );
  }

  Future<OrganicDelivery> confirm({
    required String deliveryId,
    required int revision,
  }) {
    final account = currentUserId;
    return _runIdempotent(
      account: account,
      scope: 'res.$deliveryId',
      args: <String, Object?>{
        'action': 'confirmar',
        'deliveryId': deliveryId,
        'revision': revision,
      },
      call: (key) => _service.confirmDelivery(
        account,
        deliveryId: deliveryId,
        key: key,
        revision: revision,
      ),
    );
  }

  Future<OrganicDelivery> cancel({
    required String deliveryId,
    required int revision,
    String? reason,
  }) {
    final account = currentUserId;
    final trimmedReason = reason?.trim();
    return _runIdempotent(
      account: account,
      scope: 'res.$deliveryId',
      args: <String, Object?>{
        'action': 'cancelar',
        'deliveryId': deliveryId,
        'revision': revision,
        'reason': (trimmedReason == null || trimmedReason.isEmpty)
            ? null
            : trimmedReason,
      },
      call: (key) => _service.cancelDelivery(
        account,
        deliveryId: deliveryId,
        key: key,
        revision: revision,
        reason: trimmedReason,
      ),
    );
  }

  Future<void> clearPending(String account, String scope) async {
    await _storage.remove(_journalKey(account, scope));
  }

  Future<OrganicDelivery> _runIdempotent({
    required String account,
    required String scope,
    required Map<String, Object?> args,
    required Future<OrganicDelivery> Function(String key) call,
  }) async {
    if (!isEnabled) {
      throw const OrganicDeliveryException(
        'Las entregas de aprovechamiento orgánico aún no están habilitadas.',
        kind: OrganicDeliveryErrorKind.unavailable,
      );
    }
    _requireAccount(account);
    final lockKey = '$account:$scope';
    if (!_inFlight.add(lockKey)) {
      throw const OrganicDeliveryException(
        'Ya hay una operación de entrega orgánica en curso.',
        kind: OrganicDeliveryErrorKind.validation,
      );
    }
    try {
      final storageKey = _journalKey(account, scope);
      final encodedArgs = jsonEncode(args);
      String key;
      final existingRaw = await _storage.getString(storageKey);
      _requireAccount(account);
      if (existingRaw != null) {
        final decoded = _tryDecode(existingRaw);
        if (decoded != null && jsonEncode(decoded['args']) == encodedArgs) {
          key = decoded['key'] as String;
        } else {
          key = const Uuid().v4();
          await _storage.setString(
            storageKey,
            jsonEncode({'key': key, 'args': args}),
          );
        }
      } else {
        key = const Uuid().v4();
        await _storage.setString(
          storageKey,
          jsonEncode({'key': key, 'args': args}),
        );
      }
      _requireAccount(account);
      final result = await call(key);
      if (_supabase.currentUser?.id == account) {
        await _storage.remove(storageKey);
      }
      return result;
    } on OrganicDeliveryException catch (error) {
      if (!error.preserveRetryKey && _supabase.currentUser?.id == account) {
        await _storage.remove(_journalKey(account, scope));
      }
      rethrow;
    } finally {
      _inFlight.remove(lockKey);
    }
  }

  Map<String, dynamic>? _tryDecode(String raw) {
    try {
      final parsed = jsonDecode(raw);
      if (parsed is Map && parsed['key'] is String && parsed['args'] is Map) {
        return Map<String, dynamic>.from(parsed);
      }
    } catch (_) {}
    return null;
  }
}
