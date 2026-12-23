import 'package:flutter/foundation.dart';

import '../../../../core/network/marketplace_revision.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/product_phase.dart';
import '../../data/repositories/products_repository.dart';

/// Estado de exploracion separado de Inicio y de las publicaciones privadas.
class CataloguePagingViewModel extends ChangeNotifier {
  CataloguePagingViewModel(
    this.repository, {
    List<AgriculturalProduct>? seed,
    DateTime Function()? clock,
    this.productIds,
  }) : _now = clock ?? DateTime.now {
    if (seed != null && productIds == null) {
      _accept(seed, false);
      _loadedAt = _now();
      excludedProducer = repository.currentUserId;
    }
    _owner = repository.currentUserId;
  }
  final ProductsRepository repository;
  final List<String>? productIds;
  final DateTime Function() _now;
  List<AgriculturalProduct> _items = const [];
  List<AgriculturalProduct> get items =>
      _owner == repository.currentUserId &&
          _revision == MarketplaceRevision.value
      ? _items
      : const [];
  bool loading = false, hasMore = true, _disposed = false;
  String? error;
  String query = '';
  String? category, excludedProducer, _owner;
  ProductPhase? phase;
  DateTime? _loadedAt;
  int _offset = 0, _request = 0, _revision = MarketplaceRevision.value;
  Future<void>? _pending;
  Object? _pendingKey;

  Future<void> load({
    String query = '',
    String? category,
    ProductPhase? phase,
    String? excludedProducer,
    bool force = false,
  }) {
    if (_disposed) return Future.value();
    final owner = repository.currentUserId;
    final key = (
      owner,
      query.trim(),
      category,
      phase,
      excludedProducer,
      MarketplaceRevision.value,
    );
    if (_pending != null && _pendingKey == key) return _pending!;
    final changed =
        owner != _owner ||
        this.query != query.trim() ||
        this.category != category ||
        this.phase != phase ||
        this.excludedProducer != excludedProducer;
    if (!changed &&
        !force &&
        _loadedAt != null &&
        _revision == MarketplaceRevision.value &&
        _now().difference(_loadedAt!) < const Duration(seconds: 30)) {
      return Future.value();
    }
    this.query = query.trim();
    this.category = category;
    this.phase = phase;
    this.excludedProducer = excludedProducer;
    _owner = owner;
    _items = const [];
    _offset = 0;
    _loadedAt = null;
    hasMore = true;
    _pendingKey = key;
    return _pending = _fetch(false);
  }

  Future<void> next() {
    if (_disposed || loading) return Future.value();
    if (_owner != repository.currentUserId ||
        _revision != MarketplaceRevision.value ||
        _loadedAt == null ||
        _now().difference(_loadedAt!) >= const Duration(seconds: 30)) {
      return load(
        query: query,
        category: category,
        phase: phase,
        excludedProducer: excludedProducer,
        force: true,
      );
    }
    if (!hasMore) return Future.value();
    _pendingKey = (
      _owner,
      query,
      category,
      phase,
      excludedProducer,
      MarketplaceRevision.value,
    );
    return _pending = _fetch(true);
  }

  void _accept(List<AgriculturalProduct> rows, bool append) {
    final page = rows.take(ProductsRepository.cataloguePageSize);
    _items = List.unmodifiable(
      {
        for (final p in [
          ...(append ? _items : <AgriculturalProduct>[]),
          ...page,
        ])
          p.id: p,
      }.values,
    );
    hasMore = rows.length > ProductsRepository.cataloguePageSize;
    _offset += page.length;
  }

  Future<void> _fetch(bool append) async {
    final request = ++_request, revision = MarketplaceRevision.value;
    final owner = _owner;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final rows = await repository
          .getCataloguePage(
            offset: _offset,
            query: query,
            category: category,
            phase: phase,
            excludedProducer: excludedProducer,
            productIds: productIds,
          )
          .timeout(const Duration(seconds: 12));
      if (_disposed ||
          request != _request ||
          owner != repository.currentUserId) {
        return;
      }
      if (revision != MarketplaceRevision.value) {
        _loadedAt = null;
        _items = const [];
        error = 'Los datos cambiaron. Actualiza el catálogo.';
        return;
      }
      _accept(rows, append);
      _revision = revision;
      if (!append) _loadedAt = _now();
    } catch (_) {
      if (!_disposed && request == _request) {
        error = 'No se pudo actualizar el catalogo. Intenta de nuevo.';
      }
    } finally {
      if (!_disposed && request == _request) {
        loading = false;
        _pending = null;
        _pendingKey = null;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _request++;
    super.dispose();
  }
}
