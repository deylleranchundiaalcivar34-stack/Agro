import 'package:flutter/foundation.dart';

import '../../data/models/admin_user.dart';
import '../../data/repositories/admin_users_repository.dart';

/// Coordina búsqueda, filtros y paginación sin presentar resultados obsoletos.
class AdminUsersViewModel extends ChangeNotifier {
  AdminUsersViewModel(this.repository);
  final AdminUsersRepository repository;
  static const pageSize = 25;
  AdminUsersPage? page;
  String query = '';
  String? role;
  int offset = 0;
  bool loading = false;
  bool error = false;
  int _request = 0;
  bool _disposed = false;
  Future<void> load({bool reset = false}) async {
    if (reset) offset = 0;
    final request = ++_request;
    loading = true;
    error = false;
    notifyListeners();
    try {
      final result = await repository.fetch(
        query: query,
        role: role,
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

  Future<void> search(String value) {
    query = value.trim();
    return load(reset: true);
  }

  Future<void> filter(String? value) {
    role = value;
    return load(reset: true);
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
