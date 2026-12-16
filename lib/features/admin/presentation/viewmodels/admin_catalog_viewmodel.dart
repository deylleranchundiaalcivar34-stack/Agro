import 'dart:async';

import '../../../../core/network/marketplace_revision.dart';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/models/admin_catalog_reference.dart';
import '../../data/services/admin_catalog_service.dart';

class AdminCatalogViewModel extends ChangeNotifier {
  AdminCatalogViewModel(this.service);

  final AdminCatalogService service;
  AdminCatalogPage? page;
  String query = '';
  int? categoryId;
  ReferenceStatus? status;
  bool descending = false;
  int offset = 0;
  bool loading = false;
  bool saving = false;
  String? error;
  int _request = 0;
  bool _disposed = false;

  Completer<void>? _pendingLoad;
  Object? _pendingKey;
  Future<void> load({bool firstPage = false}) async {
    if (_disposed) return;
    if (firstPage) offset = 0;
    final key = (query, categoryId, status, descending, offset);
    if (_pendingLoad != null && _pendingKey == key) return _pendingLoad!.future;
    final completion = Completer<void>();
    _pendingLoad = completion;
    _pendingKey = key;
    final request = ++_request;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final result = await service.fetch(
        query: query,
        categoryId: categoryId,
        status: status,
        descending: descending,
        offset: offset,
      );
      if (_disposed || request != _request) return;
      if (categoryId != null && !result.categories.containsKey(categoryId)) {
        categoryId = null;
        await load(firstPage: true);
        return;
      }
      if (offset > 0 && offset >= result.total) {
        await load(firstPage: true);
        return;
      }
      page = result;
    } on PostgrestException catch (exception) {
      if (_disposed || request != _request) return;
      error = switch (exception.code) {
        'PGRST202' ||
        '42883' => 'La gestión de referencias aún no está disponible.',
        '42501' => 'Tu sesión no tiene permiso para consultar las referencias.',
        _ => 'No se pudieron cargar las referencias.',
      };
    } catch (_) {
      if (!_disposed && request == _request) {
        error = 'No se pudieron cargar las referencias.';
      }
    } finally {
      completion.complete();
      if (identical(_pendingLoad, completion)) {
        _pendingLoad = null;
        _pendingKey = null;
      }
      if (!_disposed && request == _request) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<String?> save(AdminCatalogReference reference) async {
    if (_disposed || saving) return 'Ya hay una operación en curso.';
    saving = true;
    notifyListeners();
    try {
      await service.save(reference);
      MarketplaceRevision.invalidateReferences();
      if (!_disposed) await load(firstPage: true);
      return null;
    } on PostgrestException catch (exception) {
      return switch (exception.code) {
        'PGRST202' ||
        '42883' => 'La gestión de referencias aún no está disponible.',
        '22023' || '23514' => 'Revisa los nombres, el estado y las fuentes de la referencia y sus sinónimos.',
        '23503' => 'La categoría ya no existe. Actualiza el listado.',
        '23505' =>
          'Ya existe esa referencia o hay sinónimos repetidos para ella.',
        '42501' => 'Tu sesión no tiene permiso para guardar referencias.',
        '40001' =>
          'Alguien editó esta referencia. Cierra y actualiza el listado.',
        'P0002' => 'La referencia ya no existe. Actualiza el listado.',
        _ => 'No se pudo guardar la referencia. Intenta de nuevo.',
      };
    } catch (_) {
      return 'No se pudo guardar la referencia. Intenta de nuevo.';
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
