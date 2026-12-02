import 'package:flutter/foundation.dart';

import '../../data/models/admin_category.dart';
import '../../data/repositories/admin_categories_repository.dart';

/// Gestiona la búsqueda e impide mostrar respuestas antiguas de otra consulta.
class AdminCategoriesViewModel extends ChangeNotifier {
  AdminCategoriesViewModel(this.repository);
  final AdminCategoriesRepository repository;
  AdminCategoriesResult? result;
  String query = '';
  bool loading = false, error = false, _disposed = false;
  int _request = 0;

  Future<void> load() async {
    final request = ++_request;
    loading = true;
    error = false;
    notifyListeners();
    try {
      final data = await repository.fetch(query: query);
      if (_disposed || request != _request) return;
      result = data;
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

  Future<void> search(String value) {
    query = value.trim();
    return load();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
