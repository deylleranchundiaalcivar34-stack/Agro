import 'package:flutter/foundation.dart';

import '../../data/models/product_inventory.dart';
import '../../data/models/product_inventory_history.dart';
import '../../data/services/product_inventory_service.dart';

typedef ReadInventoryHistory = Future<InventoryHistoryPage> Function(
  InventoryHistoryFilter filter,
  DateTime? from,
  DateTime? until,
  String? cursor,
);

/// Mantiene el saldo vigente y la página filtrada como consultas independientes.
class ProductInventoryHistoryViewModel extends ChangeNotifier {
  ProductInventoryHistoryViewModel({
    required this._readStock,
    required this._readHistory,
  });

  final Future<ProductInventory> Function() _readStock;
  final ReadInventoryHistory _readHistory;
  InventoryHistoryFilter filter = InventoryHistoryFilter.all;
  DateTime? from;
  DateTime? until;
  ProductInventory? stock;
  List<InventoryHistoryItem> items = const [];
  String? cursor;
  String? error;
  bool loading = false;
  bool loadingMore = false;
  int _revision = 0;
  bool _disposed = false;

  Future<void> selectFilter(InventoryHistoryFilter value) {
    filter = value;
    return refresh();
  }

  Future<void> selectDates(DateTime? start, DateTime? endExclusive) {
    from = start;
    until = endExclusive;
    return refresh();
  }

  Future<void> refresh() => _load(append: false);

  // La corrección nueva se registra hoy y puede quedar fuera del filtro anterior.
  Future<void> showNewCorrection() {
    filter = InventoryHistoryFilter.externalCorrections;
    from = null;
    until = null;
    return refresh();
  }

  Future<void> more() async {
    if (loading || loadingMore || cursor == null) return;
    await _load(append: true);
  }

  // Las respuestas de filtros anteriores se descartan incluso si llegan tarde.
  Future<void> _load({required bool append}) async {
    if (_disposed) return;
    final revision = ++_revision;
    final selectedFilter = filter;
    final selectedFrom = from;
    final selectedUntil = until;
    final after = append ? cursor : null;
    error = null;
    loading = !append;
    loadingMore = append;
    if (!append) {
      stock = null;
      items = const [];
      cursor = null;
    }
    notifyListeners();
    try {
      if (!append) {
        final current = await _readStock();
        if (_disposed || revision != _revision) return;
        stock = current;
        if (!current.incorporated) return;
      }
      final page = await _readHistory(
        selectedFilter,
        selectedFrom,
        selectedUntil,
        after,
      );
      if (_disposed || revision != _revision) return;
      items = append ? [...items, ...page.items] : page.items;
      cursor = page.cursor;
    } catch (failure) {
      if (_disposed || revision != _revision) return;
      error = failure is InventoryException
          ? failure.message
          : 'No se pudo consultar el historial de inventario.';
    } finally {
      if (!_disposed && revision == _revision) {
        loading = false;
        loadingMore = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
