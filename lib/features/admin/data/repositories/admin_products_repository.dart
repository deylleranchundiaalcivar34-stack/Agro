import '../models/admin_product.dart';
import '../services/admin_products_service.dart';

/// Convierte la respuesta paginada en modelos de lectura.
class AdminProductsRepository {
  AdminProductsRepository(this.service);
  final AdminProductsService service;
  Future<AdminProductsPage> fetch({
    required String query,
    required int? category,
    required String? phase,
    required bool? visible,
    required int offset,
    required int limit,
  }) async => AdminProductsPage.fromMap(
    await service.fetch(
      query: query,
      category: category,
      phase: phase,
      visible: visible,
      offset: offset,
      limit: limit,
    ),
  );
}
