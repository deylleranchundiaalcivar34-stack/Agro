import 'package:flutter/foundation.dart';

import '../../data/models/admin_product.dart';
import '../../data/repositories/admin_products_repository.dart';

/// Coordina filtros y evita mostrar respuestas antiguas de consultas concurrentes.
class AdminProductsViewModel extends ChangeNotifier {
  AdminProductsViewModel(this.repository);
  final AdminProductsRepository repository;
  static const int pageSize = 25;
  static const phases = [
    'Preventa',
    'Venta directa',
    'Canales alternativos',
    'Aprovechamiento orgánico',
  ];
  AdminProductsPage? page;
  String query = '';
  int? category;
  String? phase;
  bool? visible;
  int offset = 0, _request = 0;
  bool loading = false, error = false, _disposed = false;
  Future<void> load({bool reset = false}) async {
    if (reset) offset = 0;
    final request = ++_request;
    loading = true;
    error = false;
    notifyListeners();
    try {
      final result = await repository.fetch(
        query: query,
        category: category,
        phase: phase,
        visible: visible,
        offset: offset,
        limit: pageSize,
      );
      if (_disposed || request != _request) return;
      page = result;
    } catch (_) {
      if (_disposed || request != _request) return;
      error = true;
    } finally {
      if (!_disposed && request == _request) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> next() {
    if (page != null && offset + pageSize < page!.total) offset += pageSize;
    return load();
  }

  Future<void> previous() {
    offset = (offset - pageSize).clamp(0, offset);
    return load();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
