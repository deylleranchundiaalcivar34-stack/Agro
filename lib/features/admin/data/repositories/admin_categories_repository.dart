import '../models/admin_category.dart';
import '../services/admin_categories_service.dart';

/// Expone el listado de categorías y las operaciones administrativas de escritura.
class AdminCategoriesRepository {
  AdminCategoriesRepository(this.service);
  final AdminCategoriesService service;
  Future<AdminCategoriesResult> fetch({required String query}) async =>
      AdminCategoriesResult.fromMap(await service.fetch(query: query));

  // Las reglas de integridad de la categoría se aplican en la RPC.
  Future<void> save({int? id, required String name}) =>
      service.save(id: id, name: name);

  // Delega la eliminación protegida a la RPC.
  Future<void> delete(int id) => service.delete(id);
}
