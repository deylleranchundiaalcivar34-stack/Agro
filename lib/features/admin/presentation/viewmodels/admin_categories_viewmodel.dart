import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/models/admin_category.dart';
import '../../data/repositories/admin_categories_repository.dart';

/// Gestiona el listado, la búsqueda y el guardado administrativo.
class AdminCategoriesViewModel extends ChangeNotifier {
  AdminCategoriesViewModel(this.repository);
  final AdminCategoriesRepository repository;
  AdminCategoriesResult? result;
  String query = '';
  bool loading = false, error = false, _disposed = false;
  bool saving = false;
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
    // La RPC compara tildes y mayúsculas sobre los datos originales.
    query = trimOuterWhitespace(value);
    return load();
  }

  // Recorta Unicode White_Space en ambos extremos, igual que la migración de categorías.
  static const maxNameLength = 100;
  static const _nameWhitespace =
      r'[\u0009-\u000D\u0020\u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]';
  static final _nameEdges = RegExp('^$_nameWhitespace+|$_nameWhitespace+\$');

  static String trimOuterWhitespace(String value) =>
      value.replaceAll(_nameEdges, '');

  static String? validateName(String? value) {
    final name = trimOuterWhitespace(value ?? '');
    if (name.isEmpty) return 'Ingresa un nombre para la categoría.';
    if (name.runes.length > maxNameLength) {
      return 'El nombre debe tener como máximo 100 caracteres.';
    }
    return null;
  }

  // Serializa guardados y vuelve a consultar el listado con el filtro vigente.
  Future<String?> save({int? id, required String name}) async {
    if (saving || _disposed) return 'Ya hay un guardado en curso.';
    final validation = validateName(name);
    if (validation != null) return validation;
    saving = true;
    notifyListeners();
    try {
      await repository.save(id: id, name: trimOuterWhitespace(name));
      if (!_disposed) await load();
      return null;
    } on PostgrestException catch (exception) {
      return switch (exception.code) {
        '22023' => 'Revisa el nombre de la categoría.',
        '23505' => 'Ya existe una categoría con ese nombre.',
        '42501' => 'Tu sesión no tiene permiso para guardar categorías.',
        'P0002' => 'La categoría ya no existe. Actualiza el listado.',
        _ => 'No se pudo guardar la categoría. Intenta de nuevo.',
      };
    } catch (_) {
      return 'No se pudo guardar la categoría. Intenta de nuevo.';
    } finally {
      saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  // Comparte el bloqueo de escritura con creación y edición y recarga el filtro vigente.
  Future<String?> delete(int id) async {
    if (saving || _disposed) return 'Ya hay una operación en curso.';
    saving = true;
    notifyListeners();
    try {
      await repository.delete(id);
      if (!_disposed) await load();
      return null;
    } on PostgrestException catch (exception) {
      if (!_disposed &&
          (exception.code == '23503' || exception.code == 'P0002')) {
        await load();
      }
      return switch (exception.code) {
        '23503' => 'No se puede eliminar esta categoría. Está vinculada a publicaciones, recomendaciones o referencias del catálogo agrícola.',
        '42501' => 'Tu sesión no tiene permiso para eliminar categorías.',
        'P0002' => 'La categoría ya no existe.',
        _ => 'No se pudo eliminar la categoría. Intenta de nuevo.',
      };
    } catch (_) {
      return 'No se pudo eliminar la categoría. Intenta de nuevo.';
    } finally {
      saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
