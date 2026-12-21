import '../../../products/data/models/phase_proposal.dart';

/// Ámbito sobre el que se define una regla o periodo comercial.
enum AdminRuleScopeType { product, type, category }

/// Origen efectivo tras aplicar la prioridad Publicación > Tipo agrícola > Categoría > Sin configuración.
enum AdminEffectiveSource {
  product,
  type,
  category,
  none;

  String get label => switch (this) {
    AdminEffectiveSource.product => 'Producto específico',
    AdminEffectiveSource.type => 'Tipo agrícola',
    AdminEffectiveSource.category => 'Categoría',
    AdminEffectiveSource.none => 'Sin configuración',
  };

  String labelFor({bool typesEnabled = false}) => switch (this) {
    AdminEffectiveSource.product =>
      typesEnabled ? 'Publicación específica' : 'Producto específico',
    AdminEffectiveSource.type => 'Tipo agrícola',
    AdminEffectiveSource.category => 'Categoría',
    AdminEffectiveSource.none =>
      typesEnabled ? 'Sin regla' : 'Sin configuración',
  };
}

/// Estado temporal de una versión de regla respecto al día actual en Ecuador.
enum AdminRuleTimelineState {
  active,
  future,
  superseded;

  String get label => switch (this) {
    AdminRuleTimelineState.active => 'Vigente',
    AdminRuleTimelineState.future => 'Programada (futura)',
    AdminRuleTimelineState.superseded => 'Reemplazada',
  };
}

/// Ámbito objetivo (categoría, tipo agrícola o publicación) para listar o configurar reglas.
class AdminRuleScope {
  const AdminRuleScope.category({
    required int id,
    required this.label,
  }) : type = AdminRuleScopeType.category,
       categoryId = id,
       agriculturalTypeId = null,
       productId = null,
       categoryLabel = null,
       agriculturalTypeLabel = null;

  const AdminRuleScope.typeScope({
    required int id,
    required this.label,
    this.categoryId,
    this.categoryLabel,
  }) : type = AdminRuleScopeType.type,
       agriculturalTypeId = id,
       productId = null,
       agriculturalTypeLabel = label;

  const AdminRuleScope.product({
    required String id,
    required this.label,
    this.categoryId,
    this.agriculturalTypeId,
    this.categoryLabel,
    this.agriculturalTypeLabel,
  }) : type = AdminRuleScopeType.product,
       productId = id;

  final AdminRuleScopeType type;
  final int? categoryId;
  final int? agriculturalTypeId;
  final String? productId;
  final String label;
  final String? categoryLabel;
  final String? agriculturalTypeLabel;

  String get scopeTitle => switch (type) {
    AdminRuleScopeType.product => 'Excepción por publicación',
    AdminRuleScopeType.type => 'Regla de tipo agrícola',
    AdminRuleScopeType.category => 'Regla de categoría',
  };
}

/// Versión de regla de periodos comerciales persistida en `private.fase021_reglas`.
class AdminCommercialRule {
  const AdminCommercialRule({
    required this.id,
    required this.effectiveFrom,
    required this.directSaleDays,
    required this.alternativeChannelsDays,
  });

  final int id;
  final DateTime effectiveFrom;
  final int directSaleDays;
  final int alternativeChannelsDays;

  int get organicReviewDays => directSaleDays + alternativeChannelsDays;
  String get effectiveFromIso => phaseDate(effectiveFrom);

  factory AdminCommercialRule.fromMap(Map<String, dynamic> map) {
    final id = (map['id_regla'] as num?)?.toInt();
    final rawDate = map['vigente_desde']?.toString();
    final direct = (map['dias_venta_directa'] as num?)?.toInt() ??
        (map['dias_alternativos'] as num?)?.toInt();
    final total = (map['dias_revision_organica'] as num?)?.toInt();
    final alternative = (map['dias_canales_alternativos'] as num?)?.toInt() ??
        (total != null && direct != null ? total - direct : null);
    final parsed = rawDate == null ? null : DateTime.tryParse(rawDate);
    if (id == null || parsed == null || direct == null || alternative == null) {
      throw const FormatException('Formato inválido de regla comercial');
    }
    return AdminCommercialRule(
      id: id,
      effectiveFrom: DateTime(parsed.year, parsed.month, parsed.day),
      directSaleDays: direct,
      alternativeChannelsDays: alternative,
    );
  }
}

/// Resultado de evaluar la regla efectiva para una publicación y sus calendarios.
class AdminEffectiveRule {
  const AdminEffectiveRule({
    required this.source,
    required this.effectiveRule,
    required this.categoryRule,
    this.typeRule,
    required this.productRules,
    this.typeRules = const [],
    required this.categoryRules,
    required this.evaluatedDay,
  });

  final AdminEffectiveSource source;
  final AdminCommercialRule? effectiveRule;
  final AdminCommercialRule? categoryRule;
  final AdminCommercialRule? typeRule;
  final List<AdminCommercialRule> productRules;
  final List<AdminCommercialRule> typeRules;
  final List<AdminCommercialRule> categoryRules;
  final DateTime evaluatedDay;

  bool get hasConfiguredRule => effectiveRule != null;

  List<AdminCommercialRule> get futureProductRules => [
    for (final rule in productRules)
      if (rule.effectiveFrom.isAfter(evaluatedDay)) rule,
  ];

  List<AdminCommercialRule> get futureTypeRules => [
    for (final rule in typeRules)
      if (rule.effectiveFrom.isAfter(evaluatedDay)) rule,
  ];

  List<AdminCommercialRule> get futureCategoryRules => [
    for (final rule in categoryRules)
      if (rule.effectiveFrom.isAfter(evaluatedDay)) rule,
  ];

  AdminRuleTimelineState stateOf(
    AdminCommercialRule candidate,
    List<AdminCommercialRule> scopeRules,
  ) {
    if (candidate.effectiveFrom.isAfter(evaluatedDay)) {
      return AdminRuleTimelineState.future;
    }
    final active = activeInList(scopeRules, today: evaluatedDay);
    if (active?.id == candidate.id) return AdminRuleTimelineState.active;
    return AdminRuleTimelineState.superseded;
  }

  static AdminCommercialRule? activeInList(
    List<AdminCommercialRule> rules, {
    DateTime? today,
  }) {
    final day = today ?? phaseToday();
    AdminCommercialRule? best;
    for (final rule in rules) {
      if (rule.effectiveFrom.isAfter(day)) continue;
      if (best == null || rule.effectiveFrom.isAfter(best.effectiveFrom)) {
        best = rule;
      }
    }
    return best;
  }

  /// Aplica la precedencia del motor:
  /// Publicación específica > Tipo agrícola > Categoría > Sin regla (`ORDER BY ..., vigente_desde DESC LIMIT 1`).
  static AdminEffectiveRule resolve({
    required List<AdminCommercialRule> productRules,
    List<AdminCommercialRule> typeRules = const [],
    required List<AdminCommercialRule> categoryRules,
    DateTime? today,
  }) {
    final day = today ?? phaseToday();
    final sortedProduct = List<AdminCommercialRule>.of(productRules)
      ..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom));
    final sortedType = List<AdminCommercialRule>.of(typeRules)
      ..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom));
    final sortedCategory = List<AdminCommercialRule>.of(categoryRules)
      ..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom));
    final activeProduct = activeInList(sortedProduct, today: day);
    final activeType = activeInList(sortedType, today: day);
    final activeCategory = activeInList(sortedCategory, today: day);
    if (activeProduct != null) {
      return AdminEffectiveRule(
        source: AdminEffectiveSource.product,
        effectiveRule: activeProduct,
        typeRule: activeType,
        categoryRule: activeCategory,
        productRules: sortedProduct,
        typeRules: sortedType,
        categoryRules: sortedCategory,
        evaluatedDay: day,
      );
    }
    if (activeType != null) {
      return AdminEffectiveRule(
        source: AdminEffectiveSource.type,
        effectiveRule: activeType,
        typeRule: activeType,
        categoryRule: activeCategory,
        productRules: sortedProduct,
        typeRules: sortedType,
        categoryRules: sortedCategory,
        evaluatedDay: day,
      );
    }
    if (activeCategory != null) {
      return AdminEffectiveRule(
        source: AdminEffectiveSource.category,
        effectiveRule: activeCategory,
        typeRule: activeType,
        categoryRule: activeCategory,
        productRules: sortedProduct,
        typeRules: sortedType,
        categoryRules: sortedCategory,
        evaluatedDay: day,
      );
    }
    return AdminEffectiveRule(
      source: AdminEffectiveSource.none,
      effectiveRule: null,
      typeRule: null,
      categoryRule: null,
      productRules: sortedProduct,
      typeRules: sortedType,
      categoryRules: sortedCategory,
      evaluatedDay: day,
    );
  }
}
