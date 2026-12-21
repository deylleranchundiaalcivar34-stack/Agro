import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/network/module_controls.dart';
import '../../../products/data/models/agricultural_type.dart';
import '../../../products/data/models/phase_proposal.dart';
import '../../data/models/admin_category.dart';
import '../../data/models/admin_commercial_rule.dart';
import '../../data/models/admin_product.dart';
import '../../data/repositories/admin_categories_repository.dart';
import '../../data/repositories/admin_commercial_rules_repository.dart';
import '../../data/repositories/admin_products_repository.dart';

enum AdminCategoryRuleFilter { all, unconfigured, configured }

/// Coordina consulta, prioridad producto > categoría, validaciones, idempotencia y auditoría.
class AdminCommercialRulesViewModel extends ChangeNotifier {
  AdminCommercialRulesViewModel(
    this.repository, {
    this.categoriesRepository,
    this.productsRepository,
    this.canManageAdmin,
  });

  final AdminCommercialRulesRepository repository;
  final AdminCategoriesRepository? categoriesRepository;
  final AdminProductsRepository? productsRepository;
  final bool Function()? canManageAdmin;

  static const int maxTotalDays = 2147483647;
  static const Uuid _uuid = Uuid();

  final Map<int, List<AdminCommercialRule>> _categoryCalendars = {};
  final Map<int, List<AdminCommercialRule>> _typeCalendars = {};
  final Map<String, List<AdminCommercialRule>> _productCalendars = {};
  final Map<int, List<AgriculturalTypeItem>> _typesByCategory = {};
  final Map<String, ProductPeriodStatus> _productPeriodStatuses = {};
  final Map<String, String> _pendingKeys = {};

  List<AdminCategory> categories = const [];
  List<AdminProduct> searchedProducts = const [];
  List<Map<String, dynamic>> productCategoriesCatalog = const [];
  AdminCategoryRuleFilter filter = AdminCategoryRuleFilter.all;
  String categoryQuery = '';
  String typeQuery = '';
  int? selectedTypeCategoryId;
  String productQuery = '';

  bool loadingOverview = false;
  bool loadingTypes = false;
  bool loadingProducts = false;
  bool loadingScope = false;
  bool saving = false;
  bool unavailable = false;
  bool denied = false;
  String? errorMessage;
  String? actionMessage;
  bool _disposed = false;
  int _overviewRequest = 0;

  bool get isAdminAuthorized => canManageAdmin?.call() ?? true;

  List<AdminCommercialRule> calendarForCategory(int categoryId) =>
      _categoryCalendars[categoryId] ?? const [];

  List<AdminCommercialRule> calendarForType(int typeId) =>
      _typeCalendars[typeId] ?? const [];

  List<AdminCommercialRule> calendarForProduct(String productId) =>
      _productCalendars[productId] ?? const [];

  List<AgriculturalTypeItem> typesForCategory(int categoryId) =>
      _typesByCategory[categoryId] ?? const [];

  ProductPeriodStatus? periodStatusForProduct(String productId) =>
      _productPeriodStatuses[productId];

  AdminCommercialRule? activeRuleForCategory(
    int categoryId, {
    DateTime? today,
  }) => AdminEffectiveRule.activeInList(
    calendarForCategory(categoryId),
    today: today,
  );

  AdminCommercialRule? activeRuleForType(
    int typeId, {
    DateTime? today,
  }) => AdminEffectiveRule.activeInList(
    calendarForType(typeId),
    today: today,
  );

  List<AdminCommercialRule> futureRulesForCategory(
    int categoryId, {
    DateTime? today,
  }) {
    final day = today ?? phaseToday();
    return [
      for (final rule in calendarForCategory(categoryId))
        if (rule.effectiveFrom.isAfter(day)) rule,
    ];
  }

  AdminEffectiveRule effectiveForProduct(
    String productId, {
    int? categoryId,
    int? agriculturalTypeId,
    DateTime? today,
  }) {
    final resolvedTypeId =
        agriculturalTypeId ?? _productPeriodStatuses[productId]?.tipo;
    return AdminEffectiveRule.resolve(
      productRules: calendarForProduct(productId),
      typeRules: resolvedTypeId == null
          ? const []
          : calendarForType(resolvedTypeId),
      categoryRules: categoryId == null
          ? const []
          : calendarForCategory(categoryId),
      today: today,
    );
  }

  int get unconfiguredCategoriesCount => categories
      .where(
        (cat) =>
            activeRuleForCategory(cat.id) == null &&
            futureRulesForCategory(cat.id).isEmpty,
      )
      .length;

  List<AdminCategory> get visibleCategories {
    final q = categoryQuery.trim().toLowerCase();
    return categories.where((cat) {
      if (q.isNotEmpty && !cat.name.toLowerCase().contains(q)) {
        return false;
      }
      final hasAny = calendarForCategory(cat.id).isNotEmpty;
      return switch (filter) {
        AdminCategoryRuleFilter.all => true,
        AdminCategoryRuleFilter.unconfigured => !hasAny,
        AdminCategoryRuleFilter.configured => hasAny,
      };
    }).toList();
  }

  int? resolveCategoryIdByName(String categoryName) {
    final normalized = categoryName.trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'sin categoría') return null;
    for (final cat in categories) {
      if (cat.name.trim().toLowerCase() == normalized) return cat.id;
    }
    for (final entry in productCategoriesCatalog) {
      final name = (entry['nombre'] as String?)?.trim().toLowerCase();
      if (name == normalized) return (entry['id'] as num?)?.toInt();
    }
    return null;
  }

  static bool isUnavailableError(Object error) =>
      error is PostgrestException &&
      const {'PGRST202', '42883'}.contains(error.code);

  static String mapError(Object error) {
    // La desactivación de tipos no afecta a las reglas comerciales históricas.
    if (ModuleControls.agriculturalTypesDisabled(error)) {
      return ModuleControls.agriculturalMessage;
    }
    if (error is PostgrestException) {
      if (error.code == '55000' && error.details == 'PLAZO_COMERCIAL_FIJADO') {
        return 'Esta versión ya está asignada a publicaciones. Crea una nueva regla con otra fecha de vigencia.';
      }
      return switch (error.code) {
        'PGRST202' || '42883' =>
          'Las reglas comerciales todavía no están disponibles en el servidor.',
        '42501' =>
          'Acceso denegado: se requiere una sesión de administrador activa.',
        '40001' =>
          'La regla cambió desde tu última consulta. Actualiza antes de guardar o retirar.',
        '22023' =>
          'Revisa la fecha de vigencia, el ámbito y que los periodos sean válidos (suma mínima de 1 día).',
        '23514' =>
          'La referencia o el ámbito seleccionado no cumple las restricciones del catálogo.',
        _ =>
          'No se pudo completar la operación. Conservamos los datos ingresados para reintentar.',
      };
    }
    if (error is FormatException || error is ArgumentError) {
      return 'La respuesta o los parámetros recibidos no son válidos.';
    }
    return 'Error de conexión al consultar o guardar las reglas comerciales. Intenta de nuevo.';
  }

  static String? validateDaysInput(String? raw, {required String label}) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return 'Ingresa los días para $label.';
    if (!RegExp(r'^\d+$').hasMatch(trimmed)) {
      return 'Ingresa un número entero no negativo para $label.';
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed < 0 || parsed > maxTotalDays) {
      return 'Valor fuera de rango para $label.';
    }
    return null;
  }

  static String? validatePeriodInputs({
    required DateTime? effectiveFrom,
    required String directRaw,
    required String alternativeRaw,
  }) {
    if (effectiveFrom == null) {
      return 'Selecciona la fecha desde la que regirá la regla.';
    }
    final directErr = validateDaysInput(directRaw, label: 'Venta directa');
    if (directErr != null) return directErr;
    final altErr = validateDaysInput(
      alternativeRaw,
      label: 'Canales alternativos',
    );
    if (altErr != null) return altErr;
    final direct = int.parse(directRaw.trim());
    final alt = int.parse(alternativeRaw.trim());
    final total = BigInt.from(direct) + BigInt.from(alt);
    if (total < BigInt.one) {
      return 'La suma de Venta directa y Canales alternativos debe ser al menos 1 día.';
    }
    if (total > BigInt.from(maxTotalDays)) {
      return 'La suma total excede el límite permitido.';
    }
    return null;
  }

  void setFilter(AdminCategoryRuleFilter value) {
    if (filter == value) return;
    filter = value;
    notifyListeners();
  }

  void setCategoryQuery(String value) {
    categoryQuery = value;
    notifyListeners();
  }

  void setTypeQuery(String value) {
    typeQuery = value;
    notifyListeners();
  }

  void setSelectedTypeCategory(int? categoryId) {
    selectedTypeCategoryId = categoryId;
    notifyListeners();
  }

  List<AgriculturalTypeItem> visibleTypesFor(int categoryId) {
    final items = typesForCategory(categoryId);
    final q = typeQuery.trim();
    if (q.isEmpty) return items;
    return items.where((item) => item.matchesQuery(q)).toList();
  }

  /// Carga categorías y su calendario comercial para detectar cuáles carecen de configuración.
  Future<void> loadCategoriesOverview() async {
    if (_disposed) return;
    if (!isAdminAuthorized) {
      denied = true;
      errorMessage =
          'Acceso restringido: las reglas comerciales son exclusivas del modo administrador.';
      notifyListeners();
      return;
    }
    final catsRepo = categoriesRepository;
    if (catsRepo == null) return;
    final request = ++_overviewRequest;
    loadingOverview = true;
    denied = false;
    unavailable = false;
    errorMessage = null;
    notifyListeners();
    try {
      final result = await catsRepo.fetch(query: '');
      if (_disposed || request != _overviewRequest) return;
      categories = result.categories;
      for (final category in categories) {
        if (_disposed || request != _overviewRequest) return;
        final rules = await repository.listForCategory(category.id);
        if (_disposed || request != _overviewRequest) return;
        _categoryCalendars[category.id] = rules;
      }
    } catch (e) {
      if (_disposed || request != _overviewRequest) return;
      if (isUnavailableError(e)) {
        unavailable = true;
        errorMessage = mapError(e);
      } else if (e is PostgrestException && e.code == '42501') {
        denied = true;
        errorMessage = mapError(e);
      } else {
        errorMessage = mapError(e);
      }
    } finally {
      if (!_disposed && request == _overviewRequest) {
        loadingOverview = false;
        notifyListeners();
      }
    }
  }

  Future<void> searchProducts(String query) async {
    if (_disposed) return;
    if (!isAdminAuthorized) {
      denied = true;
      errorMessage =
          'Acceso restringido: las reglas comerciales son exclusivas del modo administrador.';
      notifyListeners();
      return;
    }
    final prodRepo = productsRepository;
    if (prodRepo == null) return;
    productQuery = query.trim();
    loadingProducts = true;
    errorMessage = null;
    notifyListeners();
    try {
      final page = await prodRepo.fetch(
        query: productQuery,
        category: null,
        phase: null,
        visible: null,
        offset: 0,
        limit: 20,
      );
      if (_disposed) return;
      searchedProducts = page.products;
      productCategoriesCatalog = page.categories;
    } catch (e) {
      if (_disposed) return;
      errorMessage = mapError(e);
    } finally {
      if (!_disposed) {
        loadingProducts = false;
        notifyListeners();
      }
    }
  }

  Future<List<AgriculturalTypeItem>?> loadAgriculturalTypes(
    int categoryId, {
    bool loadRules = false,
  }) async {
    if (_disposed) return null;
    if (!isAdminAuthorized) {
      denied = true;
      errorMessage =
          'Acceso restringido: la administración de tipos es exclusiva del modo administrador.';
      notifyListeners();
      return null;
    }
    selectedTypeCategoryId = categoryId;
    loadingTypes = true;
    errorMessage = null;
    unavailable = false;
    notifyListeners();
    try {
      final items = await repository.listAgriculturalTypes(categoryId);
      if (_disposed) return null;
      _typesByCategory[categoryId] = items;
      if (loadRules) {
        final canonicalIds = {
          for (final item in items)
            if (item.tipo != null) item.tipo!,
        };
        for (final typeId in canonicalIds) {
          if (_disposed) return items;
          final rules = await repository.listForType(typeId);
          if (_disposed) return items;
          _typeCalendars[typeId] = rules;
        }
      }
      return items;
    } catch (e) {
      if (_disposed) return null;
      if (isUnavailableError(e)) unavailable = true;
      if (e is PostgrestException && e.code == '42501') denied = true;
      errorMessage = mapError(e);
      return null;
    } finally {
      if (!_disposed) {
        loadingTypes = false;
        notifyListeners();
      }
    }
  }

  Future<List<AdminCommercialRule>?> loadTypeRules(int typeId) async {
    if (_disposed) return null;
    if (!isAdminAuthorized) {
      denied = true;
      errorMessage =
          'Acceso restringido: las reglas comerciales son exclusivas del modo administrador.';
      notifyListeners();
      return null;
    }
    loadingScope = true;
    errorMessage = null;
    unavailable = false;
    notifyListeners();
    try {
      final rules = await repository.listForType(typeId);
      if (_disposed) return null;
      _typeCalendars[typeId] = rules;
      return rules;
    } catch (e) {
      if (_disposed) return null;
      if (isUnavailableError(e)) unavailable = true;
      if (e is PostgrestException && e.code == '42501') denied = true;
      errorMessage = mapError(e);
      return null;
    } finally {
      if (!_disposed) {
        loadingScope = false;
        notifyListeners();
      }
    }
  }

  Future<String?> groupReference({
    required AgriculturalTypeItem reference,
    required int categoryId,
    required int typeId,
    required bool enabled,
  }) async {
    if (_disposed) return 'Vista cerrada.';
    if (!isAdminAuthorized) {
      return 'Acceso restringido: se requiere sesión administrativa activa.';
    }
    if (saving) return 'Ya hay una operación en curso.';
    saving = true;
    errorMessage = null;
    notifyListeners();
    final intent =
        'group|r:${reference.referencia}|t:$typeId|e:$enabled|rev:${reference.revision}';
    final key = _pendingKeys.putIfAbsent(intent, () => _uuid.v4());
    try {
      await repository.groupReference(
        key: key,
        referenceId: reference.referencia,
        typeId: typeId,
        enabled: enabled,
        expectedRevision: reference.revision,
      );
      _pendingKeys.remove(intent);
      final items = await repository.listAgriculturalTypes(categoryId);
      if (!_disposed) {
        _typesByCategory[categoryId] = items;
      }
      return null;
    } catch (e) {
      if (isUnavailableError(e)) unavailable = true;
      if (e is PostgrestException && e.code == '42501') denied = true;
      return mapError(e);
    } finally {
      saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<List<AdminCommercialRule>?> loadCategoryRules(int categoryId) async {
    if (_disposed) return null;
    if (!isAdminAuthorized) {
      denied = true;
      errorMessage =
          'Acceso restringido: las reglas comerciales son exclusivas del modo administrador.';
      notifyListeners();
      return null;
    }
    loadingScope = true;
    errorMessage = null;
    unavailable = false;
    notifyListeners();
    try {
      final rules = await repository.listForCategory(categoryId);
      if (_disposed) return null;
      _categoryCalendars[categoryId] = rules;
      return rules;
    } catch (e) {
      if (_disposed) return null;
      if (isUnavailableError(e)) unavailable = true;
      if (e is PostgrestException && e.code == '42501') denied = true;
      errorMessage = mapError(e);
      return null;
    } finally {
      if (!_disposed) {
        loadingScope = false;
        notifyListeners();
      }
    }
  }

  Future<AdminEffectiveRule?> loadProductRules({
    required String productId,
    int? categoryId,
    int? agriculturalTypeId,
    DateTime? today,
    bool inspectPeriodStatus = false,
  }) async {
    if (_disposed) return null;
    if (!isAdminAuthorized) {
      denied = true;
      errorMessage =
          'Acceso restringido: las reglas comerciales son exclusivas del modo administrador.';
      notifyListeners();
      return null;
    }
    loadingScope = true;
    errorMessage = null;
    unavailable = false;
    notifyListeners();
    try {
      var resolvedTypeId = agriculturalTypeId;
      if (inspectPeriodStatus) {
        try {
          final status = await repository.inspectProductPeriod(productId);
          if (_disposed) return null;
          _productPeriodStatuses[productId] = status;
          resolvedTypeId ??= status.tipo;
        } catch (e) {
          // Si FASE-07.3 aún no está desplegada remotamente, degradar sin bloquear reglas históricas.
          if (!isUnavailableError(e) &&
              !ModuleControls.agriculturalTypesDisabled(e)) {
            if (kDebugMode) {
              debugPrint(
                'AdminRules.loadProductRules error: ${e.runtimeType}',
              );
            }
            rethrow;
          }
        }
      }
      final effective = await repository.inspectProduct(
        productId: productId,
        categoryId: categoryId,
        agriculturalTypeId: resolvedTypeId,
        today: today,
      );
      if (_disposed) return null;
      _productCalendars[productId] = effective.productRules;
      if (resolvedTypeId != null) {
        _typeCalendars[resolvedTypeId] = effective.typeRules;
      }
      if (categoryId != null) {
        _categoryCalendars[categoryId] = effective.categoryRules;
      }
      return effective;
    } catch (e) {
      if (_disposed) return null;
      if (isUnavailableError(e)) unavailable = true;
      if (e is PostgrestException && e.code == '42501') denied = true;
      errorMessage = mapError(e);
      return null;
    } finally {
      if (!_disposed) {
        loadingScope = false;
        notifyListeners();
      }
    }
  }

  String _intentId({
    required String operation,
    String? productId,
    int? typeId,
    int? categoryId,
    required DateTime effectiveFrom,
    int? directSaleDays,
    int? alternativeChannelsDays,
    int? expectedRuleId,
  }) =>
      '$operation|p:${productId ?? ''}|t:${typeId ?? ''}|c:${categoryId ?? ''}|d:${phaseDate(effectiveFrom)}|vd:${directSaleDays ?? ''}|ca:${alternativeChannelsDays ?? ''}|exp:${expectedRuleId ?? ''}';

  String keyForIntent({
    required String operation,
    String? productId,
    int? typeId,
    int? categoryId,
    required DateTime effectiveFrom,
    int? directSaleDays,
    int? alternativeChannelsDays,
    int? expectedRuleId,
  }) {
    final id = _intentId(
      operation: operation,
      productId: productId,
      typeId: typeId,
      categoryId: categoryId,
      effectiveFrom: effectiveFrom,
      directSaleDays: directSaleDays,
      alternativeChannelsDays: alternativeChannelsDays,
      expectedRuleId: expectedRuleId,
    );
    return _pendingKeys.putIfAbsent(id, () => _uuid.v4());
  }

  Future<String?> savePeriod({
    required DateTime effectiveFrom,
    required int directSaleDays,
    required int alternativeChannelsDays,
    String? productId,
    int? typeId,
    int? categoryId,
    int? refreshCategoryId,
    int? refreshTypeId,
    int? expectedRuleId,
  }) async {
    if (_disposed) return 'Vista cerrada.';
    if (!isAdminAuthorized) {
      return 'Acceso restringido: se requiere sesión administrativa activa.';
    }
    final scopeCount =
        (productId != null ? 1 : 0) +
        (typeId != null ? 1 : 0) +
        (categoryId != null ? 1 : 0);
    if (scopeCount != 1) {
      return 'Indica exactamente una categoría, un tipo agrícola o un producto.';
    }
    if (saving) return 'Ya hay una operación en curso.';
    final localError = validatePeriodInputs(
      effectiveFrom: effectiveFrom,
      directRaw: directSaleDays.toString(),
      alternativeRaw: alternativeChannelsDays.toString(),
    );
    if (localError != null) return localError;

    saving = true;
    actionMessage = null;
    notifyListeners();

    final intent = _intentId(
      operation: 'save',
      productId: productId,
      typeId: typeId,
      categoryId: categoryId,
      effectiveFrom: effectiveFrom,
      directSaleDays: directSaleDays,
      alternativeChannelsDays: alternativeChannelsDays,
      expectedRuleId: expectedRuleId,
    );
    final key = _pendingKeys.putIfAbsent(intent, () => _uuid.v4());
    try {
      await repository.savePeriod(
        key: key,
        effectiveFrom: effectiveFrom,
        directSaleDays: directSaleDays,
        alternativeChannelsDays: alternativeChannelsDays,
        productId: productId,
        typeId: typeId,
        categoryId: categoryId,
        expectedRuleId: expectedRuleId,
      );
      _pendingKeys.remove(intent);
      if (productId != null) {
        await loadProductRules(
          productId: productId,
          categoryId: refreshCategoryId,
          agriculturalTypeId: refreshTypeId,
        );
      } else if (typeId != null) {
        await loadTypeRules(typeId);
      } else if (categoryId != null) {
        await loadCategoryRules(categoryId);
      }
      return null;
    } catch (e) {
      if (isUnavailableError(e)) unavailable = true;
      if (e is PostgrestException && e.code == '42501') denied = true;
      return mapError(e);
    } finally {
      saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> withdrawPeriod({
    required AdminCommercialRule rule,
    String? productId,
    int? typeId,
    int? categoryId,
    int? refreshCategoryId,
    int? refreshTypeId,
  }) async {
    if (_disposed) return 'Vista cerrada.';
    if (!isAdminAuthorized) {
      return 'Acceso restringido: se requiere sesión administrativa activa.';
    }
    final scopeCount =
        (productId != null ? 1 : 0) +
        (typeId != null ? 1 : 0) +
        (categoryId != null ? 1 : 0);
    if (scopeCount != 1) {
      return 'Indica exactamente una categoría, un tipo agrícola o un producto.';
    }
    if (saving) return 'Ya hay una operación en curso.';

    saving = true;
    actionMessage = null;
    notifyListeners();

    final intent = _intentId(
      operation: 'withdraw',
      productId: productId,
      typeId: typeId,
      categoryId: categoryId,
      effectiveFrom: rule.effectiveFrom,
      expectedRuleId: rule.id,
    );
    final key = _pendingKeys.putIfAbsent(intent, () => _uuid.v4());
    try {
      await repository.withdrawPeriod(
        key: key,
        effectiveFrom: rule.effectiveFrom,
        expectedRuleId: rule.id,
        productId: productId,
        typeId: typeId,
        categoryId: categoryId,
      );
      _pendingKeys.remove(intent);
      if (productId != null) {
        await loadProductRules(
          productId: productId,
          categoryId: refreshCategoryId,
          agriculturalTypeId: refreshTypeId,
        );
      } else if (typeId != null) {
        await loadTypeRules(typeId);
      } else if (categoryId != null) {
        await loadCategoryRules(categoryId);
      }
      return null;
    } catch (e) {
      if (isUnavailableError(e)) unavailable = true;
      if (e is PostgrestException && e.code == '42501') denied = true;
      return mapError(e);
    } finally {
      saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
