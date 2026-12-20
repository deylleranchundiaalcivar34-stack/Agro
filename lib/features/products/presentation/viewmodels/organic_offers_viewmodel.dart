import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/network/marketplace_revision.dart';
import '../../data/models/organic_offer.dart';
import '../../data/repositories/organic_offers_repository.dart';

/// Estado y acciones de oferta orgánica para un lote propio del productor.
class OrganicOfferDetailViewModel extends ChangeNotifier {
  OrganicOfferDetailViewModel({
    required OrganicOffersRepository repository,
    required this.productId,
    required this.ownerId,
    required this.currentUserId,
    bool? enabledOverride,
    this.onConfirmed,
  }) : _repository = repository,
       _enabled = enabledOverride ?? repository.isEnabled;

  final OrganicOffersRepository _repository;
  final String productId;
  final String ownerId;
  final String? Function() currentUserId;
  final bool _enabled;
  final ValueChanged<OrganicAvailability>? onConfirmed;

  OrganicAvailability? _availability;
  OrganicOfferException? _error;
  bool _loading = false;
  bool _submitting = false;
  bool _disposed = false;
  int _generation = 0;

  bool get isEnabled => _enabled;
  OrganicAvailability? get availability =>
      _sessionValid ? _availability : null;
  OrganicOfferException? get error => _sessionValid ? _error : null;
  String? get errorMessage => error?.message;
  bool get loading => _loading;
  bool get submitting => _submitting;
  bool get busy => _loading || _submitting;
  bool get rpcUnavailable => error?.isUnavailable == true;

  bool get _sessionValid {
    final current = currentUserId();
    return current != null && current == ownerId;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    _notify();
  }

  /// Carga el estado acreditado desde el servidor sin inventar saldos.
  Future<void> load({bool force = false}) async {
    if (!_enabled || _disposed || !_sessionValid) return;
    if (_loading || (!force && _availability != null)) return;
    final gen = ++_generation;
    _loading = true;
    _error = null;
    _notify();
    try {
      final result = await _repository.readMyAvailability(productId);
      if (_disposed || gen != _generation || !_sessionValid) return;
      _availability = result;
      if (result != null) onConfirmed?.call(result);
    } on OrganicOfferException catch (failure) {
      if (_disposed || gen != _generation) return;
      _error = failure;
    } finally {
      if (gen == _generation) {
        _loading = false;
        _notify();
      }
    }
  }

  /// Confirma cantidad física inicial de un lote histórico sin libro.
  Future<bool> reconcile(double quantity) => _runMutation((rev) async {
    final updated = await _repository.reconcileHistorical(
      productId: productId,
      revision: rev,
      quantity: quantity,
    );
    return updated;
  });

  /// Activa o reactiva la oferta orgánica privada cuando el servidor lo autoriza.
  Future<bool> offer() => _runMutation((rev) async {
    final updated = await _repository.offer(
      productId: productId,
      revision: rev,
    );
    return updated;
  });

  /// Retira la oferta orgánica conservando producto e historial.
  Future<bool> withdraw() => _runMutation((rev) async {
    final updated = await _repository.withdraw(
      productId: productId,
      revision: rev,
    );
    return updated;
  });

  Future<bool> _runMutation(
    Future<OrganicAvailability> Function(int revision) action,
  ) async {
    if (!_enabled || _disposed || _submitting || _loading || !_sessionValid) {
      return false;
    }
    final current = _availability;
    if (current == null) return false;
    final gen = ++_generation;
    _submitting = true;
    _error = null;
    _notify();
    try {
      final updated = await action(current.revision);
      if (_disposed || gen != _generation || !_sessionValid) return false;
      _availability = updated;
      onConfirmed?.call(updated);
      MarketplaceRevision.invalidate();
      return true;
    } on OrganicOfferException catch (failure) {
      if (_disposed || gen != _generation) return false;
      _error = failure;
      if (failure.isRevisionConflict) {
        _submitting = false;
        _notify();
        await load(force: true);
        // Preserva el aviso de conflicto para que el usuario sepa por qué se recargó.
        _error = failure;
        _notify();
        return false;
      }
      return false;
    } finally {
      if (gen == _generation) {
        _submitting = false;
        _notify();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Paginación por cursor para el catálogo público de Aprovechamiento orgánico.
class OrganicCatalogViewModel extends ChangeNotifier {
  OrganicCatalogViewModel({
    required OrganicOffersRepository repository,
    required this.currentUserId,
    bool? enabledOverride,
  }) : _repository = repository,
       _enabled = enabledOverride ?? repository.isEnabled;

  static const pageSize = 20;

  final OrganicOffersRepository _repository;
  final String? Function() currentUserId;
  final bool _enabled;

  List<OrganicOffer> _items = const [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  OrganicOfferException? _error;
  String? _owner;
  int _revision = MarketplaceRevision.value;
  bool _disposed = false;
  Future<void>? _pending;

  bool get isEnabled => _enabled;
  List<OrganicOffer> get items =>
      _owner == currentUserId() && _revision == MarketplaceRevision.value
      ? _items
      : const [];
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  bool get hasMore => _hasMore;
  OrganicOfferException? get error => _owner == currentUserId() ? _error : null;
  String? get errorMessage => error?.message;
  bool get rpcUnavailable => error?.isUnavailable == true;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load({bool force = false}) {
    if (!_enabled || _disposed) return Future.value();
    final account = currentUserId();
    if (account == null) {
      _items = const [];
      _hasMore = false;
      _error = null;
      _owner = null;
      _notify();
      return Future.value();
    }
    final changedSessionOrRev =
        account != _owner || _revision != MarketplaceRevision.value;
    if (!force && !changedSessionOrRev && (_loading || _items.isNotEmpty)) {
      return _pending ?? Future.value();
    }
    if (_pending != null && !force && !changedSessionOrRev) {
      return _pending!;
    }
    _owner = account;
    _revision = MarketplaceRevision.value;
    _items = const [];
    _hasMore = false;
    _error = null;
    _loading = true;
    _notify();
    final run = _fetchPage(account: account, append: false);
    _pending = run;
    return run;
  }

  Future<void> refresh() => load(force: true);

  Future<void> next() {
    if (!_enabled || _disposed || _loading || _loadingMore || !_hasMore) {
      return Future.value();
    }
    final account = currentUserId();
    if (account == null || account != _owner || _revision != MarketplaceRevision.value) {
      return load(force: true);
    }
    _loadingMore = true;
    _error = null;
    _notify();
    return _fetchPage(
      account: account,
      append: true,
      afterProductId: _items.isEmpty ? null : _items.last.productId,
    );
  }

  Future<void> _fetchPage({
    required String account,
    required bool append,
    String? afterProductId,
  }) async {
    final expectedRev = _revision;
    try {
      final page = await _repository.listOffers(
        afterProductId: afterProductId,
        limit: pageSize,
      );
      if (_disposed ||
          currentUserId() != account ||
          expectedRev != _revision) {
        return;
      }
      if (!append) {
        _items = List.unmodifiable(page);
      } else {
        final seen = {for (final item in _items) item.productId};
        final combined = [
          ..._items,
          for (final item in page)
            if (seen.add(item.productId)) item,
        ];
        _items = List.unmodifiable(combined);
      }
      _hasMore = page.length == pageSize;
      _error = null;
    } on OrganicOfferException catch (failure) {
      if (_disposed || currentUserId() != account) return;
      _error = failure;
    } finally {
      _loading = false;
      _loadingMore = false;
      _pending = null;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
