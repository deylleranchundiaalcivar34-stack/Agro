import 'agricultural_category.dart';

/// Contrato de búsqueda por nombre para el formulario y posibles fuentes complementarias.
typedef ProductNameSearch = Future<List<ProductNameSuggestion>> Function(
  String query,
);

class ProductNameSuggestion {
  const ProductNameSuggestion({required this.name, required this.category});

  final String name;
  final AgriculturalCategory category;

  factory ProductNameSuggestion.fromMap(Map<String, dynamic> map) =>
      ProductNameSuggestion(
        name: map['nombre'] as String,
        category: AgriculturalCategory.fromMap(map),
      );

  static String normalizeQuery(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll(RegExp('[úü]'), 'u')
      .replaceAll('ñ', 'n')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
}
