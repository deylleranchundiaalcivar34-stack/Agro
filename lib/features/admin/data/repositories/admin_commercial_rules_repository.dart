import '../../../products/data/models/agricultural_type.dart';
import '../models/admin_commercial_rule.dart';
import '../services/admin_commercial_rules_service.dart';

/// Encapsula lectura, resolución de prioridad y cambios atómicos de reglas comerciales.
class AdminCommercialRulesRepository {
  AdminCommercialRulesRepository(this.service);

  final AdminCommercialRulesService service;

  Future<List<AdminCommercialRule>> _parseRules(
    Future<List<Map<String, dynamic>>> rowsFuture,
  ) async {
    final rows = await rowsFuture;
    final rules = rows.map(AdminCommercialRule.fromMap).toList()
      ..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom));
    return rules;
  }

  Future<List<AdminCommercialRule>> listForCategory(int categoryId) =>
      _parseRules(service.listPeriods(categoryId: categoryId));

  Future<List<AdminCommercialRule>> listForType(int typeId) =>
      _parseRules(service.listTypePeriods(typeId));

  Future<List<AdminCommercialRule>> listForProduct(String productId) =>
      _parseRules(service.listPeriods(productId: productId));

  Future<List<AgriculturalTypeItem>> listAgriculturalTypes(
    int categoryId,
  ) async {
    final rows = await service.listAgriculturalTypes(categoryId);
    return rows.map(AgriculturalTypeItem.fromJson).toList();
  }

  Future<Map<String, dynamic>> groupReference({
    required String key,
    required int referenceId,
    required int typeId,
    required bool enabled,
    required int expectedRevision,
  }) => service.groupReference(
    key: key,
    referenceId: referenceId,
    typeId: typeId,
    enabled: enabled,
    expectedRevision: expectedRevision,
  );

  Future<ProductPeriodStatus> inspectProductPeriod(String productId) async {
    final row = await service.inspectProductPeriod(productId);
    return ProductPeriodStatus.fromJson(row);
  }

  Future<AdminEffectiveRule> inspectProduct({
    required String productId,
    int? categoryId,
    int? agriculturalTypeId,
    DateTime? today,
  }) async {
    final productFuture = listForProduct(productId);
    final typeFuture = agriculturalTypeId == null
        ? Future.value(const <AdminCommercialRule>[])
        : listForType(agriculturalTypeId);
    final categoryFuture = categoryId == null
        ? Future.value(const <AdminCommercialRule>[])
        : listForCategory(categoryId);
    final results = await Future.wait([
      productFuture,
      typeFuture,
      categoryFuture,
    ]);
    return AdminEffectiveRule.resolve(
      productRules: results[0],
      typeRules: results[1],
      categoryRules: results[2],
      today: today,
    );
  }

  Future<AdminCommercialRule> savePeriod({
    required String key,
    required DateTime effectiveFrom,
    required int directSaleDays,
    required int alternativeChannelsDays,
    String? productId,
    int? categoryId,
    int? typeId,
    int? expectedRuleId,
  }) async {
    final row = typeId != null
        ? await service.configureTypePeriod(
            key: key,
            typeId: typeId,
            effectiveFrom: effectiveFrom,
            directSaleDays: directSaleDays,
            alternativeChannelsDays: alternativeChannelsDays,
            expectedRuleId: expectedRuleId,
            withdraw: false,
          )
        : await service.configurePeriod(
            key: key,
            effectiveFrom: effectiveFrom,
            directSaleDays: directSaleDays,
            alternativeChannelsDays: alternativeChannelsDays,
            productId: productId,
            categoryId: categoryId,
            expectedRuleId: expectedRuleId,
            withdraw: false,
          );
    return AdminCommercialRule.fromMap(row);
  }

  Future<int?> withdrawPeriod({
    required String key,
    required DateTime effectiveFrom,
    required int expectedRuleId,
    String? productId,
    int? categoryId,
    int? typeId,
  }) async {
    final row = typeId != null
        ? await service.configureTypePeriod(
            key: key,
            typeId: typeId,
            effectiveFrom: effectiveFrom,
            expectedRuleId: expectedRuleId,
            withdraw: true,
          )
        : await service.configurePeriod(
            key: key,
            effectiveFrom: effectiveFrom,
            productId: productId,
            categoryId: categoryId,
            expectedRuleId: expectedRuleId,
            withdraw: true,
          );
    return (row['retirada'] as num?)?.toInt();
  }
}
