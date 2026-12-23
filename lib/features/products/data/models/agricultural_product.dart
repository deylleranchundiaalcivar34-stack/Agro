// Modelo de lectura del catalogo y detalle, con categoria, fase y fotografias relacionadas.

import 'product_quantity.dart';
import 'product_unit.dart';

/// Datos de una publicacion y textos de presentacion compartidos por las vistas.
class AgriculturalProduct {
  // La creacion existente identifica esta fase por nombre, nunca por un ID fijo.
  bool get isPresale => phaseName.trim().toLowerCase() == 'preventa';
  bool get isDirectSale => phaseName.trim().toLowerCase() == 'venta directa';
  bool get isAlternativeChannels =>
      phaseName.trim().toLowerCase() == 'canales alternativos';
  bool get isOrganic =>
      phaseName.trim().toLowerCase() == 'aprovechamiento orgánico';
  String get quantityLabel =>
      isPresale ? 'Cantidad anunciada' : 'Cantidad disponible';
  String get publicQuantityLabel => isPresale
      ? 'Cantidad anunciada'
      : isOrganic
      ? 'Para aprovechamiento'
      : 'Cantidad publicada';

  String get phaseNotice {
    if (isPresale) {
      return 'Disponibilidad estimada: ${harvestLabel ?? 'por confirmar'}. '
          'No disponible de inmediato; requiere confirmar la cosecha.';
    }
    if (isAlternativeChannels) {
      return 'Otros aprovechamientos por evaluar. Aptitud de uso por confirmar.';
    }
    if (isOrganic) {
      return 'Aprovechamiento responsable. No se anuncia para consumo.';
    }
    return 'Disponibilidad por confirmar con el productor.';
  }
  String get formattedQuantity => ProductQuantity.format(availableQuantity);

  /// Presenta la cantidad sin inventar unidades para registros historicos con NULL.
  String get quantityWithUnit => unit == null
      ? '$formattedQuantity (unidad sin registrar)'
      : '$formattedQuantity ${unit!.symbol}';

  /// Corresponde a productos.unidad_medida; NULL no implica una unidad por defecto.
  final ProductUnit? unit;

  /// Anade la unidad al precio solo cuando esta registrada.
  String get priceWithUnit =>
      '\$${unitPrice.toStringAsFixed(2)}${unit == null ? '' : '/${unit!.symbol}'}';

  /// Formatea la fecha de cosecha como dia/mes/ano cuando esta disponible.
  String? get harvestLabel {
    final date = estimatedHarvestDate;
    if (date == null) return null;
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  const AgriculturalProduct({
    this.unit,
    required this.id,
    required this.producerId,
    required this.categoryId,
    required this.phaseId,
    required this.name,
    required this.availableQuantity,
    required this.unitPrice,
    required this.isPublished,
    required this.categoryName,
    required this.phaseName,
    this.estimatedHarvestDate,
    this.realHarvestDate,
    this.description,
    this.imagenUrl,
    this.fotografias = const [],
  });

  // Datos de identificacion, relaciones y valores mostrados en la publicacion.
  final String? imagenUrl;
  final List<String> fotografias;
  final String id;
  final String producerId;
  final int categoryId;
  final int phaseId;
  final String name;
  // La descripción opcional también se conserva en las copias de fase.
  final String? description;
  final double availableQuantity;
  final double unitPrice;
  final bool isPublished;
  String get visibilityLabel => isPublished ? 'Visible' : 'Oculto';

  /// Refleja un cambio confirmado de visibilidad sin perder datos ni fotografias locales.
  AgriculturalProduct withVisibility(bool visible) => AgriculturalProduct(
    unit: unit,
    id: id,
    producerId: producerId,
    categoryId: categoryId,
    phaseId: phaseId,
    name: name,
    description: description,
    availableQuantity: availableQuantity,
    unitPrice: unitPrice,
    isPublished: visible,
    categoryName: categoryName,
    phaseName: phaseName,
    estimatedHarvestDate: estimatedHarvestDate,
    realHarvestDate: realHarvestDate,
    imagenUrl: imagenUrl,
    fotografias: fotografias,
  );
  final String categoryName;

  /// Refleja la fase confirmada sin alterar visibilidad, unidad, fechas ni fotografias.
  AgriculturalProduct withDirectSale({
    required int phaseId,
    required double quantity,
    required double price,
  }) => AgriculturalProduct(
    id: id,
    producerId: producerId,
    categoryId: categoryId,
    phaseId: phaseId,
    name: name,
    description: description,
    availableQuantity: quantity,
    unitPrice: price,
    unit: unit,
    isPublished: isPublished,
    categoryName: categoryName,
    phaseName: 'Venta directa',
    estimatedHarvestDate: estimatedHarvestDate,
    realHarvestDate: realHarvestDate,
    imagenUrl: imagenUrl,
    fotografias: fotografias,
  );

  /// Conserva unidad, fotos y visibilidad tras confirmar Canales alternativos.
  AgriculturalProduct withAlternativeChannels({
    required int phaseId,
    required double quantity,
    required double price,
  }) => AgriculturalProduct(
    id: id,
    producerId: producerId,
    categoryId: categoryId,
    phaseId: phaseId,
    name: name,
    description: description,
    availableQuantity: quantity,
    unitPrice: price,
    unit: unit,
    isPublished: isPublished,
    categoryName: categoryName,
    phaseName: 'Canales alternativos',
    estimatedHarvestDate: estimatedHarvestDate,
    realHarvestDate: realHarvestDate,
    imagenUrl: imagenUrl,
    fotografias: fotografias,
  );
  AgriculturalProduct withOrganic({required int phaseId}) =>
      AgriculturalProduct(
        id: id,
        producerId: producerId,
        categoryId: categoryId,
        phaseId: phaseId,
        name: name,
        description: description,
        availableQuantity: availableQuantity,
        unitPrice: unitPrice,
        unit: unit,
        isPublished: false,
        categoryName: categoryName,
        phaseName: 'Aprovechamiento orgánico',
        estimatedHarvestDate: estimatedHarvestDate,
        imagenUrl: imagenUrl,
        fotografias: fotografias,
      );
  final String phaseName;
  final DateTime? estimatedHarvestDate;
  final DateTime? realHarvestDate;

  AgriculturalProduct withRealHarvestDate(DateTime? date) =>
      AgriculturalProduct(
        unit: unit,
        id: id,
        producerId: producerId,
        categoryId: categoryId,
        phaseId: phaseId,
        name: name,
        description: description,
        availableQuantity: availableQuantity,
        unitPrice: unitPrice,
        isPublished: isPublished,
        categoryName: categoryName,
        phaseName: phaseName,
        estimatedHarvestDate: estimatedHarvestDate,
        realHarvestDate: date,
        imagenUrl: imagenUrl,
        fotografias: fotografias,
      );

  /// Actualiza el estado local con la cantidad confirmada y conserva los demas datos.
  AgriculturalProduct withQuantity(double quantity, {ProductUnit? unit}) =>
      AgriculturalProduct(
        unit: unit ?? this.unit,
        id: id,
        producerId: producerId,
        categoryId: categoryId,
        phaseId: phaseId,
        name: name,
        description: description,
        availableQuantity: quantity,
        unitPrice: unitPrice,
        isPublished: isPublished,
        categoryName: categoryName,
        phaseName: phaseName,
        estimatedHarvestDate: estimatedHarvestDate,
        realHarvestDate: realHarvestDate,
        imagenUrl: imagenUrl,
        fotografias: fotografias,
      );

  /// Convierte la respuesta de productos y sus relaciones en el modelo de lectura.
  factory AgriculturalProduct.fromMap(Map<String, dynamic> map) {
    final fotos = List<dynamic>.from(
      map['fotografias_producto'] as List? ?? [],
    );
    // Orden estable para elegir la misma fotografia principal en cada lectura.
    fotos.sort(
      (a, b) => a['id_fotografia'].toString().compareTo(
        b['id_fotografia'].toString(),
      ),
    );
    final String? imagenUrl = fotos.isNotEmpty
        ? fotos.first['url_fotografia'] as String?
        : null;
    // Los alias categoria y fase corresponden a la seleccion del repositorio.
    final category = map['categoria'] as Map<String, dynamic>?;
    final phase = map['fase'] as Map<String, dynamic>?;
    return AgriculturalProduct(
      unit: ProductUnit.fromValue(map['unidad_medida']),
      imagenUrl: imagenUrl,
      fotografias: fotos
          .map((photo) => photo['url_fotografia'])
          .whereType<String>()
          .toList(),
      id: map['id_producto'] as String,
      producerId: map['id_productor'] as String,
      categoryId: (map['id_categoria'] as num).toInt(),
      phaseId: (map['id_fase_actual'] as num).toInt(),
      name: map['nombre_producto'] as String,
      description: map['descripcion'] as String?,
      availableQuantity: (map['cantidad_disponible'] as num).toDouble(),
      unitPrice: (map['precio_unitario'] as num).toDouble(),
      isPublished: map['estado_publicacion'] as bool? ?? false,
      categoryName: category?['nombre_categoria'] as String? ?? 'Sin categoria',
      phaseName: phase?['nombre_fase'] as String? ?? 'Sin fase',
      estimatedHarvestDate: map['fecha_estimada_cosecha'] == null
          ? null
          : DateTime.tryParse(map['fecha_estimada_cosecha'] as String),
      realHarvestDate: map['fecha_real_cosecha'] == null
          ? null
          : DateTime.tryParse(map['fecha_real_cosecha'] as String),
    );
  }
}
