/// Datos autorizados de una publicación para consulta administrativa.
class AdminProduct {
  AdminProduct.fromMap(Map<String, dynamic> m)
    : id = m['id'].toString(),
      name = m['nombre'] as String? ?? '',
      producer = m['productor'] as String? ?? '',
      categoryId = (m['id_categoria'] as num?)?.toInt(),
      category = m['categoria'] as String? ?? '',
      phase = m['fase'] as String? ?? '',
      quantity = (m['cantidad'] as num?)?.toDouble(),
      unit = m['unidad'] as String?,
      price = (m['precio'] as num?)?.toDouble(),
      visible = m['visible'] as bool?,
      harvest = DateTime.tryParse(m['cosecha']?.toString() ?? ''),
      registered = DateTime.tryParse(m['registro']?.toString() ?? ''),
      description = m['descripcion'] as String?,
      photos = (m['fotos'] as List? ?? []).whereType<String>().toList(),
      recommendations = (m['recomendaciones'] as List? ?? [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
  final String id, name, producer, category, phase;
  final int? categoryId;
  final double? quantity, price;
  final String? unit, description;
  final bool? visible;
  final DateTime? harvest, registered;
  final List<String> photos;
  // Las recomendaciones provienen de la consulta autorizada y no son descripción.
  final List<Map<String, dynamic>> recommendations;
  bool get organic => phase.trim().toLowerCase() == 'aprovechamiento orgánico';
  String get visibility => visible == null
      ? 'Visibilidad no disponible'
      : visible!
      ? 'Visible'
      : 'Oculto';
  String get amount =>
      '${quantity?.toString() ?? 'No disponible'} ${unit ?? '(unidad sin registrar)'}';
}

/// Página, filtros disponibles y contadores de toda la consulta.
class AdminProductsPage {
  AdminProductsPage.fromMap(Map<String, dynamic> m)
    : total = (m['total'] as num).toInt(),
      products = (m['productos'] as List)
          .map((e) => AdminProduct.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      counts = Map<String, dynamic>.from(m['contadores'] as Map),
      categories = (m['categorias'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
  final int total;
  final List<AdminProduct> products;
  final Map<String, dynamic> counts;
  final List<Map<String, dynamic>> categories;
}
