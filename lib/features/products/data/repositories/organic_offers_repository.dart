import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/network/supabase_service.dart';
import '../models/organic_offer.dart';
import '../services/organic_offers_service.dart';

/// Repositorio de ofertas orgánicas (ORG-03) con conservación idempotente de claves.
class OrganicOffersRepository {
  OrganicOffersRepository({
    required SupabaseService supabaseService,
    OrganicOffersService? service,
    SharedPreferencesAsync? storage,
    bool? enabledOverride,
  }) : _supabase = supabaseService,
       _service =
           service ??
           OrganicOffersService(
             supabaseService,
             enabledOverride: enabledOverride,
           ),
       _storageOverride = storage;

  final SupabaseService _supabase;
  final OrganicOffersService _service;
  final SharedPreferencesAsync? _storageOverride;

  // Se instancia bajo demanda para no requerir SharedPreferencesAsync en pruebas sin escritura.
  SharedPreferencesAsync get _storage =>
      _storageOverride ?? SharedPreferencesAsync();

  static final _activeOperations = <String, Future<OrganicAvailability>>{};

  bool get isEnabled => _service.isEnabled;

  String _requireAccount() =>
      _supabase.currentUser?.id ??
      (throw const OrganicOfferException(
        'Inicia sesión para continuar.',
        kind: OrganicErrorKind.unauthorized,
      ));

  /// Lista ofertas orgánicas disponibles. Con el flag apagado devuelve vacío sin llamar RPC.
  Future<List<OrganicOffer>> listOffers({
    String? afterProductId,
    int limit = 20,
  }) async {
    if (!isEnabled) return const [];
    final account = _requireAccount();
    return _service.listOffers(
      account,
      afterProductId: afterProductId,
      limit: limit,
    );
  }

  /// Consulta disponibilidad del titular. Con el flag apagado devuelve `null` sin llamar RPC.
  Future<OrganicAvailability?> readMyAvailability(String productId) async {
    if (!isEnabled) return null;
    final account = _requireAccount();
    return _service.readMyAvailability(account, productId);
  }

  /// Confirma existencia física inicial reutilizando el mismo UUID ante reintentos.
  Future<OrganicAvailability> reconcileHistorical({
    required String productId,
    required int revision,
    required double quantity,
  }) => _runIdempotent(
    action: 'conciliar',
    productId: productId,
    revision: revision,
    quantity: quantity,
    invoke: (account, key) => _service.reconcileHistorical(
      account,
      productId: productId,
      key: key,
      revision: revision,
      quantity: quantity,
    ),
  );

  /// Activa la oferta orgánica conservando el UUID por intención mientras no confirme el servidor.
  Future<OrganicAvailability> offer({
    required String productId,
    required int revision,
  }) => _runIdempotent(
    action: 'ofrecer',
    productId: productId,
    revision: revision,
    invoke: (account, key) =>
        _service.offer(account, productId: productId, key: key, revision: revision),
  );

  /// Retira la oferta orgánica conservando el UUID por intención ante fallos de red.
  Future<OrganicAvailability> withdraw({
    required String productId,
    required int revision,
  }) => _runIdempotent(
    action: 'retirar',
    productId: productId,
    revision: revision,
    invoke: (account, key) => _service.withdraw(
      account,
      productId: productId,
      key: key,
      revision: revision,
    ),
  );

  Future<OrganicAvailability> _runIdempotent({
    required String action,
    required String productId,
    required int revision,
    double? quantity,
    required Future<OrganicAvailability> Function(String account, String key)
    invoke,
  }) {
    if (!isEnabled) {
      return Future.error(
        const OrganicOfferException(
          'Las ofertas de aprovechamiento orgánico aún no están habilitadas.',
          kind: OrganicErrorKind.unavailable,
        ),
      );
    }
    final account = _requireAccount();
    final argId = const Uuid().v5(
      Namespace.url.value,
      jsonEncode([account, action, productId, revision, quantity]),
    );
    final slotKey = 'agro.org03.pending.$argId';
    return _activeOperations.putIfAbsent(slotKey, () async {
      // Un rechazo actual no resuelve un envío anterior con el mismo UUID.
      var createdHere = false;
      try {
        final existing = await _storage.getString(slotKey);
        final key = (existing != null && existing.trim().isNotEmpty)
            ? existing.trim()
            : const Uuid().v4();
        if (existing == null || existing.trim().isEmpty) {
          await _storage.setString(slotKey, key);
          createdHere = true;
        }
        if (_requireAccount() != account) {
          throw const OrganicOfferException(
            'La sesión orgánica cambió.',
            kind: OrganicErrorKind.unauthorized,
          );
        }
        final result = await invoke(account, key);
        await _storage.remove(slotKey);
        return result;
      } on OrganicOfferException catch (error) {
        if (createdHere && !error.preserveRetryKey) {
          await _storage.remove(slotKey);
        }
        rethrow;
      } finally {
        _activeOperations.remove(slotKey);
      }
    });
  }
}
