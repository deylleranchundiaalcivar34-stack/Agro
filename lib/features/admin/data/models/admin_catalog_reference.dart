enum ReferenceStatus {
  pending('pendiente', 'Pendiente'),
  approved('aprobado', 'Aprobada'),
  rejected('rechazado', 'Rechazada');

  const ReferenceStatus(this.code, this.label);

  final String code;
  final String label;

  static ReferenceStatus fromCode(String code) =>
      values.firstWhere((status) => status.code == code);
}

/// Datos de origen de la referencia o de un sinónimo.
class CatalogSource {
  const CatalogSource({required this.name, this.url, this.originalName});

  final String name;
  final String? url;
  final String? originalName;

  factory CatalogSource.fromMap(Map<String, dynamic> map) => CatalogSource(
    name: map['fuente'] as String,
    url: map['fuente_url'] as String?,
    originalName: map['nombre_en_fuente'] as String?,
  );

  Map<String, dynamic> toMap() => {
    'fuente': name,
    'fuente_url': url,
    'nombre_en_fuente': originalName,
  };
}

class CatalogAlias {
  const CatalogAlias({required this.name, required this.source});

  final String name;
  final CatalogSource source;

  factory CatalogAlias.fromMap(Map<String, dynamic> map) => CatalogAlias(
    name: map['nombre'] as String,
    source: CatalogSource.fromMap(map),
  );

  Map<String, dynamic> toMap() => {'nombre': name, ...source.toMap()};
}

class AdminCatalogReference {
  const AdminCatalogReference({
    this.id,
    this.version,
    required this.name,
    required this.categoryId,
    this.variety,
    this.scientificName,
    required this.source,
    required this.status,
    required this.aliases,
  });

  final int? id;
  final String? version;
  final String name;
  final int categoryId;
  final String? variety;
  final String? scientificName;
  final CatalogSource source;
  final ReferenceStatus status;
  final List<CatalogAlias> aliases;

  factory AdminCatalogReference.fromMap(Map<String, dynamic> map) =>
      AdminCatalogReference(
        id: (map['id'] as num).toInt(),
        version: map['version'] as String,
        name: map['nombre'] as String,
        categoryId: (map['id_categoria'] as num).toInt(),
        variety: map['variedad'] as String?,
        scientificName: map['nombre_cientifico'] as String?,
        source: CatalogSource.fromMap(map),
        status: ReferenceStatus.fromCode(map['estado'] as String),
        aliases: (map['alias'] as List)
            .cast<Map<String, dynamic>>()
            .map(CatalogAlias.fromMap)
            .toList(),
      );

  Map<String, dynamic> toMap() => {
    'nombre': name,
    'id_categoria': categoryId,
    'variedad': variety,
    'nombre_cientifico': scientificName,
    ...source.toMap(),
    'estado': status.code,
    'alias': aliases.map((alias) => alias.toMap()).toList(),
  };
}

class AdminCatalogPage {
  const AdminCatalogPage({
    required this.total,
    required this.categories,
    required this.references,
  });

  final int total;
  final Map<int, String> categories;
  final List<AdminCatalogReference> references;

  factory AdminCatalogPage.fromMap(Map<String, dynamic> map) =>
      AdminCatalogPage(
        total: (map['total'] as num).toInt(),
        categories: {
          for (final category in (map['categorias'] as List).cast<Map>())
            (category['id'] as num).toInt(): category['nombre'] as String,
        },
        references: (map['referencias'] as List)
            .cast<Map<String, dynamic>>()
            .map(AdminCatalogReference.fromMap)
            .toList(),
      );
}
