/// Datos de lectura administrativa y dependencias de una categoría.
class AdminCategory {
  const AdminCategory({
    required this.id,
    required this.name,
    required this.products,
    required this.recommendations,
  });
  final int id, products, recommendations;
  final String name;

  factory AdminCategory.fromMap(Map<String, dynamic> map) => AdminCategory(
    id: (map['id'] as num).toInt(),
    name: map['nombre'] as String,
    products: (map['productos'] as num).toInt(),
    recommendations: (map['recomendaciones'] as num).toInt(),
  );
}

/// Contadores globales y categorías que coinciden con la búsqueda.
class AdminCategoriesResult {
  const AdminCategoriesResult({
    required this.categories,
    required this.total,
    required this.withProducts,
    required this.withoutProducts,
  });
  final List<AdminCategory> categories;
  final int total, withProducts, withoutProducts;

  factory AdminCategoriesResult.fromMap(Map<String, dynamic> map) {
    final counts = Map<String, dynamic>.from(map['contadores'] as Map);
    return AdminCategoriesResult(
      categories: (map['categorias'] as List)
          .map(
            (e) => AdminCategory.fromMap(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      total: (counts['total'] as num).toInt(),
      withProducts: (counts['con_productos'] as num).toInt(),
      withoutProducts: (counts['sin_productos'] as num).toInt(),
    );
  }
}
