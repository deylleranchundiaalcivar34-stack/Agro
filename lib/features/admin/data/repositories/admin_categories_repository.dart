import '../models/admin_category.dart';
import '../services/admin_categories_service.dart';

/// Convierte la respuesta administrativa en un modelo de lectura.
class AdminCategoriesRepository {
  AdminCategoriesRepository(this.service);
  final AdminCategoriesService service;
  Future<AdminCategoriesResult> fetch({required String query}) async =>
      AdminCategoriesResult.fromMap(await service.fetch(query: query));
}
