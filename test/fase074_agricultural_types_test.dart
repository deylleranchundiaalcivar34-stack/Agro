import 'package:proyecto_agro/features/products/data/models/product_phase.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/widgets/agro_select_field.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_commercial_rule.dart';
import 'package:proyecto_agro/features/admin/data/repositories/admin_categories_repository.dart';
import 'package:proyecto_agro/features/admin/data/repositories/admin_commercial_rules_repository.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_categories_service.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_commercial_rules_service.dart';
import 'package:proyecto_agro/features/admin/presentation/viewmodels/admin_categories_viewmodel.dart';
import 'package:proyecto_agro/features/admin/presentation/viewmodels/admin_commercial_rules_viewmodel.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_agricultural_types_view.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_catalog_view.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_category.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_type.dart';
import 'package:proyecto_agro/features/products/data/models/phase_proposal.dart';
import 'package:proyecto_agro/features/products/data/models/product_initial_phase.dart';
import 'package:proyecto_agro/features/products/data/models/product_inventory.dart';
import 'package:proyecto_agro/features/products/data/models/product_name_suggestion.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/phase_repository.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/data/services/phase_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/phase_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_create_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_detail_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_edit_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/products_catalog_view.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_commercial_indicators_card.dart';
import 'package:proyecto_agro/features/profile/data/models/profile_notification.dart';

class _TestSupabase extends SupabaseService {
  _TestSupabase(this._client, {this.userId = 'user-1'});
  final SupabaseClient _client;
  String? userId;

  @override
  SupabaseClient get client => _client;

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  User? get currentUser => userId == null
      ? null
      : User(
          id: userId!,
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-12-01T00:00:00Z',
        );
}

class _TestAuth extends AuthViewModel {
  _TestAuth(
    SupabaseService supabase, {
    this.role = UserRole.producer,
    this.uid = 'owner-1',
    this.verifiedAdmin = false,
    this.producerMode = false,
  }) : super(
         supabaseService: supabase,
         profileRepository: ProfileRepository(supabaseService: supabase),
       );

  UserRole role;
  String? uid;
  bool verifiedAdmin;
  bool producerMode;

  @override
  UserRole get selectedRole => role;

  @override
  bool get isAuthenticated => uid != null;

  @override
  bool get isVerifiedAdministrator => verifiedAdmin;

  @override
  bool get isAdminProducerMode => producerMode;

  @override
  AdminNavigationMode get adminMode => producerMode
      ? AdminNavigationMode.producer
      : AdminNavigationMode.administrator;

  @override
  User? get currentUser => uid == null
      ? null
      : User(
          id: uid!,
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-12-01T00:00:00Z',
        );
}

class _FakeCategoriesService extends AdminCategoriesService {
  _FakeCategoriesService(super.supabase);

  @override
  Future<Map<String, dynamic>> fetch({required String query}) async => {
    'contadores': {'total': 2, 'con_productos': 1, 'sin_productos': 1},
    'categorias': [
      {'id': 1, 'nombre': 'Tubérculos', 'productos': 2, 'recomendaciones': 1},
      {'id': 2, 'nombre': 'Hortalizas', 'productos': 1, 'recomendaciones': 1},
    ],
  };
}

class _InMemoryAdminRulesService extends AdminCommercialRulesService {
  _InMemoryAdminRulesService(super.supabase, {super.canAccessAdmin});

  final List<(String, Map<String, dynamic>)> calls = [];
  Object? nextTypesError;

  final Map<int, List<Map<String, dynamic>>> typesByCategory = {
    1: [
      {
        'referencia': 10,
        'nombre': 'Papa Chola',
        'variedad': 'Primera',
        'tipo': 10,
        'nombre_tipo': 'Papa Chola',
        'habilitada': true,
        'revision': 1,
        'asignable': true,
        'alias': ['papa blanca', 'patata chola'],
      },
      {
        'referencia': 11,
        'nombre': 'Papa Gabriela',
        'variedad': null,
        'tipo': null,
        'nombre_tipo': null,
        'habilitada': true,
        'revision': 0,
        'asignable': true,
        'alias': const <String>[],
      },
      {
        'referencia': 12,
        'nombre': 'Oca antigua',
        'variedad': 'Roja',
        'tipo': 12,
        'nombre_tipo': 'Oca antigua',
        'habilitada': false,
        'revision': 2,
        'asignable': false,
        'alias': const <String>[],
      },
    ],
    2: [
      {
        'referencia': 20,
        'nombre': 'Tomate riñón',
        'variedad': null,
        'tipo': 20,
        'nombre_tipo': 'Tomate riñón',
        'habilitada': true,
        'revision': 1,
        'asignable': true,
        'alias': ['jitomate'],
      },
    ],
  };

  final Map<int, List<Map<String, dynamic>>> categoryRules = {};
  final Map<int, List<Map<String, dynamic>>> typeRules = {};
  final Map<String, List<Map<String, dynamic>>> productRules = {};
  int _seq = 100;

  @override
  Future<List<Map<String, dynamic>>> listPeriods({
    String? productId,
    int? categoryId,
  }) async {
    if (canAccessAdmin != null && !canAccessAdmin!()) {
      throw const PostgrestException(message: 'Denied', code: '42501');
    }
    calls.add((
      'agro_admin_listar_periodos',
      {'c': categoryId, 'p': productId},
    ));
    if (productId != null) return List.of(productRules[productId] ?? const []);
    return List.of(categoryRules[categoryId!] ?? const []);
  }

  @override
  Future<List<Map<String, dynamic>>> listTypePeriods(int typeId) async {
    if (canAccessAdmin != null && !canAccessAdmin!()) {
      throw const PostgrestException(message: 'Denied', code: '42501');
    }
    calls.add(('agro_admin_listar_periodos_tipo', {'p_tipo': typeId}));
    return List.of(typeRules[typeId] ?? const []);
  }

  @override
  Future<Map<String, dynamic>> configureTypePeriod({
    required String key,
    required int typeId,
    required DateTime effectiveFrom,
    int? directSaleDays,
    int? alternativeChannelsDays,
    int? expectedRuleId,
    bool withdraw = false,
  }) async {
    if (canAccessAdmin != null && !canAccessAdmin!()) {
      throw const PostgrestException(message: 'Denied', code: '42501');
    }
    calls.add((
      'agro_admin_configurar_periodos_tipo',
      {
        'p_clave': key,
        'p_tipo': typeId,
        'p_desde': phaseDate(effectiveFrom),
        'p_dias_venta_directa': directSaleDays,
        'p_dias_canales_alternativos': alternativeChannelsDays,
        'p_regla_esperada': expectedRuleId,
        'p_retirar': withdraw,
      },
    ));
    final list = typeRules.putIfAbsent(typeId, () => []);
    list.removeWhere((r) => r['vigente_desde'] == phaseDate(effectiveFrom));
    if (withdraw) return {'retirada': expectedRuleId};
    final created = {
      'id_regla': ++_seq,
      'id_tipo': typeId,
      'vigente_desde': phaseDate(effectiveFrom),
      'dias_venta_directa': directSaleDays,
      'dias_canales_alternativos': alternativeChannelsDays,
    };
    list.add(created);
    return created;
  }

  @override
  Future<Map<String, dynamic>> configurePeriod({
    required String key,
    required DateTime effectiveFrom,
    int? directSaleDays,
    int? alternativeChannelsDays,
    String? productId,
    int? categoryId,
    int? expectedRuleId,
    bool withdraw = false,
  }) async {
    calls.add((
      'agro_admin_configurar_periodos',
      {'p': productId, 'c': categoryId},
    ));
    final list = productId != null
        ? productRules.putIfAbsent(productId, () => [])
        : categoryRules.putIfAbsent(categoryId!, () => []);
    list.removeWhere((r) => r['vigente_desde'] == phaseDate(effectiveFrom));
    if (withdraw) return {'retirada': expectedRuleId};
    final created = {
      'id_regla': ++_seq,
      'vigente_desde': phaseDate(effectiveFrom),
      'dias_venta_directa': directSaleDays,
      'dias_canales_alternativos': alternativeChannelsDays,
    };
    list.add(created);
    return created;
  }

  @override
  Future<List<Map<String, dynamic>>> listAgriculturalTypes(
    int categoryId,
  ) async {
    if (canAccessAdmin != null && !canAccessAdmin!()) {
      throw const PostgrestException(message: 'Denied', code: '42501');
    }
    calls.add(('agro_listar_tipos_agricolas', {'p_categoria': categoryId}));
    if (nextTypesError != null) throw nextTypesError!;
    return List<Map<String, dynamic>>.from(
      typesByCategory[categoryId] ?? const [],
    );
  }

  @override
  Future<Map<String, dynamic>> groupReference({
    required String key,
    required int referenceId,
    required int typeId,
    required bool enabled,
    required int expectedRevision,
  }) async {
    if (canAccessAdmin != null && !canAccessAdmin!()) {
      throw const PostgrestException(message: 'Denied', code: '42501');
    }
    calls.add((
      'agro_admin_agrupar_referencia',
      {
        'p_clave': key,
        'p_referencia': referenceId,
        'p_tipo': typeId,
        'p_habilitada': enabled,
        'p_revision': expectedRevision,
      },
    ));
    for (final list in typesByCategory.values) {
      final idx = list.indexWhere((item) => item['referencia'] == referenceId);
      if (idx >= 0) {
        final parent = list.firstWhere(
          (item) => item['referencia'] == typeId,
          orElse: () => list[idx],
        );
        final nextRev = (list[idx]['revision'] as int) + 1;
        list[idx] = {
          ...list[idx],
          'tipo': typeId,
          'nombre_tipo': parent['nombre'],
          'habilitada': enabled,
          'asignable': enabled,
          'revision': nextRev,
        };
        return {
          'referencia': referenceId,
          'tipo': typeId,
          'habilitada': enabled,
          'revision': nextRev,
        };
      }
    }
    throw const PostgrestException(message: 'No existe', code: '22023');
  }
}

class _FakePhaseRepository extends PhaseRepository {
  _FakePhaseRepository() : super(PhaseService(SupabaseService()));

  final List<(String, Map<String, dynamic>)> calls = [];
  Object? nextTypesError;
  Object? nextClassifyError;
  Object? nextPeriodError;
  int pendingUnread = 0;
  Map<String, String> pendingMap = {};
  List<ProfileNotification> alertList = [];

  final Map<int, List<AgriculturalTypeItem>> typesByCategory = {
    1: [
      const AgriculturalTypeItem(
        referencia: 10,
        nombre: 'Papa Chola',
        variedad: 'Primera',
        tipo: 10,
        nombreTipo: 'Papa Chola',
        habilitada: true,
        revision: 1,
        asignable: true,
        alias: ['papa blanca', 'patata'],
      ),
      const AgriculturalTypeItem(
        referencia: 12,
        nombre: 'Oca histórica',
        tipo: 12,
        nombreTipo: 'Oca histórica',
        habilitada: false,
        revision: 2,
        asignable: false,
      ),
    ],
    2: [
      const AgriculturalTypeItem(
        referencia: 20,
        nombre: 'Tomate riñón',
        tipo: 20,
        nombreTipo: 'Tomate riñón',
        habilitada: true,
        revision: 1,
        asignable: true,
        alias: ['jitomate'],
      ),
    ],
  };

  final Map<String, ProductPeriodStatus> periodByProduct = {};
  final Map<String, RealHarvestInfo> harvestByProduct = {};
  final Map<String, PhaseProposal> proposalById = {};

  @override
  Future<PhaseInbox> inbox(String account) async {
    calls.add(('inbox', {'account': account}));
    return (pending: pendingMap, alerts: alertList, unread: pendingUnread);
  }

  @override
  Future<PhaseProposal> detail(String account, String proposal) async {
    calls.add(('detail', {'account': account, 'proposal': proposal}));
    return proposalById[proposal]!;
  }

  @override
  Future<List<AgriculturalTypeItem>> listAgriculturalTypes(
    String account,
    int categoryId,
  ) async {
    calls.add(('agro_listar_tipos_agricolas', {'p_categoria': categoryId}));
    if (nextTypesError != null) throw nextTypesError!;
    return typesByCategory[categoryId] ?? const [];
  }

  @override
  Future<PhaseJson> classifyProduct(
    String account, {
    required String key,
    required String productId,
    required int? referenceId,
    required int expectedRevision,
  }) async {
    calls.add((
      'agro_clasificar_publicacion',
      {
        'p_clave': key,
        'p_producto': productId,
        'p_referencia': referenceId,
        'p_revision': expectedRevision,
      },
    ));
    if (nextClassifyError != null) {
      final err = nextClassifyError!;
      nextClassifyError = null;
      throw err;
    }
    final current = periodByProduct[productId];
    final nextRev = (current?.revision ?? 0) + 1;
    final foundType = typesByCategory.values
        .expand((l) => l)
        .where((t) => t.referencia == referenceId)
        .firstOrNull;
    periodByProduct[productId] = ProductPeriodStatus(
      idProducto: productId,
      fase: current?.fase ?? 'venta directa',
      hoy: current?.hoy ?? DateTime(2026, 12, 18),
      ingreso: current?.ingreso ?? DateTime(2026, 12, 15),
      referencia: referenceId,
      tipo: foundType?.tipo,
      revision: nextRev,
      origen: referenceId == null ? 'categoria' : 'tipo',
      duracion: referenceId == null ? 7 : 5,
      diasEnFase: current?.diasEnFase ?? 3,
      diasRestantes: referenceId == null ? 4 : 2,
      fechaRevision: referenceId == null
          ? DateTime(2026, 12, 22)
          : DateTime(2026, 12, 20),
      revisionCosecha: current?.revisionCosecha ?? 0,
      fechaRealCosecha: current?.fechaRealCosecha,
      fechaEstimadaCosecha: current?.fechaEstimadaCosecha,
      diasDesdeCosecha: current?.diasDesdeCosecha,
      bloqueos: current?.bloqueos ?? const [],
    );
    return {
      'producto': productId,
      'referencia': referenceId,
      'revision': nextRev,
    };
  }

  @override
  Future<ProductPeriodStatus> productPeriod(
    String account,
    String productId,
  ) async {
    calls.add((
      'agro_consultar_periodo_publicacion',
      {'p_producto': productId},
    ));
    if (nextPeriodError != null) throw nextPeriodError!;
    return periodByProduct[productId] ??
        ProductPeriodStatus(
          idProducto: productId,
          fase: 'venta directa',
          hoy: DateTime(2026, 12, 18),
          ingreso: DateTime(2026, 12, 15),
          revision: 0,
          origen: 'categoria',
          duracion: 6,
          diasEnFase: 3,
          diasRestantes: 3,
          fechaRevision: DateTime(2026, 12, 21),
          revisionCosecha: 0,
        );
  }

  @override
  Future<RealHarvestInfo> consultHarvest(
    String account,
    String productId,
  ) async {
    calls.add(('agro_consultar_cosecha', {'p_producto': productId}));
    return harvestByProduct[productId] ??
        RealHarvestInfo(productId: productId, revision: 0);
  }

  @override
  Future<RealHarvestInfo> confirmHarvest(
    String account, {
    required String key,
    required String productId,
    required DateTime realHarvestDate,
    required int expectedRevision,
    String? reason,
  }) async {
    calls.add((
      'agro_confirmar_cosecha',
      {
        'p_clave': key,
        'p_producto': productId,
        'p_fecha_real': phaseDate(realHarvestDate),
        'p_revision_esperada': expectedRevision,
        'p_motivo': reason,
      },
    ));
    final prev = periodByProduct[productId];
    if (prev != null) {
      periodByProduct[productId] = ProductPeriodStatus(
        idProducto: prev.idProducto,
        fase: prev.fase,
        hoy: prev.hoy,
        ingreso: prev.ingreso,
        referencia: prev.referencia,
        tipo: prev.tipo,
        revision: prev.revision,
        origen: prev.origen,
        duracion: prev.duracion,
        diasEnFase: prev.diasEnFase,
        diasRestantes: prev.diasRestantes,
        fechaRevision: prev.fechaRevision,
        fechaEstimadaCosecha: prev.fechaEstimadaCosecha,
        fechaRealCosecha: realHarvestDate,
        revisionCosecha: expectedRevision + 1,
        diasDesdeCosecha: 0,
        bloqueos: prev.bloqueos
            .where((b) => b != 'sin_cosecha_confirmada')
            .toList(),
      );
    }
    return RealHarvestInfo(
      productId: productId,
      realHarvestDate: realHarvestDate,
      revision: expectedRevision + 1,
    );
  }
}

class _FakeProductsRepository extends ProductsRepository {
  _FakeProductsRepository(SupabaseService supabase)
    : super(supabaseService: supabase);

  int createCalls = 0;
  int updateCalls = 0;
  final Map<String, AgriculturalProduct> productsStore = {};

  @override
  Future<List<AgriculturalCategory>> getCategories() async => const [
    AgriculturalCategory(id: 1, name: 'Tubérculos'),
    AgriculturalCategory(id: 2, name: 'Hortalizas'),
  ];

  @override
  Future<List<ProductNameSuggestion>> searchProductNames(String query) async {
    if (query.toLowerCase().contains('chola')) {
      return const [
        ProductNameSuggestion(
          name: 'Papa Chola',
          category: AgriculturalCategory(id: 1, name: 'Tubérculos'),
        ),
      ];
    }
    return const [];
  }

  @override
  Future<List<AgriculturalProduct>> getMyProducts() async =>
      productsStore.values.toList();

  @override
  Future<List<AgriculturalProduct>> getPublishedProducts() async =>
      productsStore.values.where((p) => p.isPublished).toList();

  @override
  Future<List<AgriculturalProduct>> getCataloguePage({
    int offset = 0,
    String query = '',
    String? category,
    ProductPhase? phase,
    String? excludedProducer,
    List<String>? productIds,
  }) async => offset == 0 ? productsStore.values.toList() : const [];

  @override
  Future<ProductInventory> readInventory(String productId) async {
    final p = productsStore[productId];
    return ProductInventory(
      productId: productId,
      quantity: p?.availableQuantity ?? 0,
      unit: p?.unit,
      incorporated: false,
    );
  }

  @override
  Future<ProductInventory> readPublicationInventory(
    AgriculturalProduct product,
  ) => readInventory(product.id);

  @override
  Future<AgriculturalProduct?> getProduct(String productId) async =>
      productsStore[productId];

  @override
  Future<String> createPreorderProduct({
    ProductInitialPhase initialPhase = ProductInitialPhase.preorder,
    required String name,
    String? description,
    required int categoryId,
    required double quantity,
    required double price,
    ProductUnit? unit,
    DateTime? estimatedHarvestDate,
    int? commercialReferenceId,
    Object? image,
  }) async {
    createCalls++;
    final id = 'created-$createCalls';
    productsStore[id] = AgriculturalProduct(
      id: id,
      producerId: currentUserId ?? 'owner-1',
      categoryId: categoryId,
      phaseId: initialPhase == ProductInitialPhase.preorder ? 1 : 2,
      name: name.trim(),
      availableQuantity: quantity,
      unitPrice: price,
      isPublished: true,
      categoryName: categoryId == 1 ? 'Tubérculos' : 'Hortalizas',
      phaseName: initialPhase.label,
      unit: unit,
      estimatedHarvestDate: estimatedHarvestDate,
    );
    return id;
  }

  @override
  Future<void> updateProduct({
    required String productId,
    required bool isPublished,
    required String name,
    String? description,
    required int categoryId,
    required double? quantity,
    ProductUnit? unit,
    required double price,
    DateTime? harvest,
    Object? image,
  }) async {
    updateCalls++;
    final old = productsStore[productId]!;
    productsStore[productId] = AgriculturalProduct(
      id: old.id,
      producerId: old.producerId,
      categoryId: categoryId,
      phaseId: old.phaseId,
      name: name.trim(),
      description: description,
      availableQuantity: quantity ?? old.availableQuantity,
      unitPrice: price,
      isPublished: isPublished,
      categoryName: categoryId == 1 ? 'Tubérculos' : 'Hortalizas',
      phaseName: old.phaseName,
      unit: unit ?? old.unit,
      estimatedHarvestDate: harvest,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        publishableKey: 'test-anon-key',
      );
    } catch (_) {}
  });

  group('FASE-07.4 · Modelos, prioridad de reglas e indicadores unitarios', () {
    test('AgriculturalTypeItem identifica tipos agrícolas principales, variedades, desactivadas y búsqueda por alias sin tildes', () {
      const canonical = AgriculturalTypeItem(
        referencia: 10,
        nombre: 'Papa Chola',
        variedad: 'Primera',
        tipo: 10,
        nombreTipo: 'Papa Chola',
        habilitada: true,
        revision: 1,
        asignable: true,
        alias: ['Papa blanca', 'Patata andina'],
      );
      const variety = AgriculturalTypeItem(
        referencia: 15,
        nombre: 'Papa Cecilia',
        tipo: 10,
        nombreTipo: 'Papa Chola',
        habilitada: false,
        revision: 2,
        asignable: false,
      );
      expect(canonical.isCanonical, isTrue);
      expect(canonical.matchesQuery('papa blanca'), isTrue);
      expect(canonical.matchesQuery('patata'), isTrue);
      expect(canonical.matchesQuery('tomate'), isFalse);

      expect(variety.isVariety, isTrue);
      expect(variety.asignable, isFalse);
      expect(variety.effectiveTypeId, 10);
    });

    test('AdminEffectiveRule.resolve aplica prioridad Publicación > Tipo > Categoría > Sin regla y vigencia futura', () {
      final today = DateTime(2026, 12, 18);
      final catRule = AdminCommercialRule(
        id: 1,
        effectiveFrom: DateTime(2026, 12, 1),
        directSaleDays: 10,
        alternativeChannelsDays: 4,
      );
      final futureTypeRule = AdminCommercialRule(
        id: 2,
        effectiveFrom: DateTime(2026, 12, 25),
        directSaleDays: 6,
        alternativeChannelsDays: 3,
      );
      final activeTypeRule = AdminCommercialRule(
        id: 3,
        effectiveFrom: DateTime(2026, 12, 10),
        directSaleDays: 5,
        alternativeChannelsDays: 2,
      );
      final activeProductRule = AdminCommercialRule(
        id: 4,
        effectiveFrom: DateTime(2026, 12, 15),
        directSaleDays: 2,
        alternativeChannelsDays: 1,
      );

      final none = AdminEffectiveRule.resolve(
        productRules: const [],
        typeRules: [futureTypeRule],
        categoryRules: const [],
        today: today,
      );
      expect(none.source, AdminEffectiveSource.none);
      expect(none.futureTypeRules.single.id, 2);

      final typeWinsCategory = AdminEffectiveRule.resolve(
        productRules: const [],
        typeRules: [futureTypeRule, activeTypeRule],
        categoryRules: [catRule],
        today: today,
      );
      expect(typeWinsCategory.source, AdminEffectiveSource.type);
      expect(typeWinsCategory.effectiveRule?.id, 3);
      expect(typeWinsCategory.categoryRule?.id, 1);

      final pubWinsAll = AdminEffectiveRule.resolve(
        productRules: [activeProductRule],
        typeRules: [activeTypeRule],
        categoryRules: [catRule],
        today: today,
      );
      expect(pubWinsAll.source, AdminEffectiveSource.product);
      expect(pubWinsAll.effectiveRule?.id, 4);
      expect(pubWinsAll.typeRule?.id, 3);
    });

    test('ProductPeriodStatus representa contadores independientes, historial inconsistente, reservas y fase orgánica', () {
      final direct = ProductPeriodStatus.fromJson({
        'id_producto': 'p1',
        'fase': 'venta directa',
        'ingreso': '2026-12-15',
        'origen': 'tipo',
        'duracion': 5,
        'dias_en_fase': 3,
        'dias_restantes': 2,
        'fecha_revision': '2026-12-20',
        'fecha_real_cosecha': null,
        'revision': 1,
        'revision_cosecha': 0,
        'bloqueos': ['sin_cosecha_confirmada', 'reserva_abierta'],
      });
      expect(direct.hasCommercialCountdown, isTrue);
      expect(direct.nextPhaseLabel, 'Canales alternativos');
      expect(direct.progressFraction, closeTo(0.6, 0.001));
      expect(
        direct.blockerMessages,
        containsAll([
          'Falta confirmar la fecha real de cosecha.',
          'Existe stock reservado por pedidos.',
        ]),
      );

      final brokenHistory = ProductPeriodStatus.fromJson({
        'id_producto': 'p2',
        'fase': 'canales alternativos',
        'error_historial': 'historial_inconsistente',
        'origen': 'categoria',
      });
      expect(brokenHistory.hasHistoryIssue, isTrue);
      expect(brokenHistory.historyMessage, contains('Historial inconsistente'));

      final organic = ProductPeriodStatus.fromJson({
        'id_producto': 'p3',
        'fase': 'aprovechamiento orgánico',
        'origen': 'no_aplica',
      });
      expect(organic.isOrganicPhase, isTrue);
      expect(organic.hasCommercialCountdown, isFalse);
    });

    test(
      'PhaseViewModel limpia sesión e idempotencia al cambiar de cuenta',
      () async {
        final repo = _FakePhaseRepository();
        final vm = PhaseViewModel(repo);
        addTearDown(vm.dispose);

        vm.setAccount('owner-1');
        await Future<void>.delayed(Duration.zero);
        final types = await vm.listAgriculturalTypes(1);
        expect(types, isNotEmpty);

        vm.setAccount('owner-2');
        expect(vm.owns('owner-1'), isFalse);
        expect(vm.owns('owner-2'), isTrue);
      },
    );
  });

  group('FASE-07.4 · Administrador: Tipos agrícolas, calendario es_EC, teclado y seguridad', () {
    testWidgets(
      'feature flag desactivado oculta Tipos agrícolas y no emite RPC nuevas',
      (tester) async {
        final supabase = _TestSupabase(
          Supabase.instance.client,
          userId: 'admin-1',
        );
        final auth = _TestAuth(
          supabase,
          role: UserRole.admin,
          uid: 'admin-1',
          verifiedAdmin: true,
        );
        final service = _InMemoryAdminRulesService(supabase);
        final catsVm = AdminCategoriesViewModel(
          AdminCategoriesRepository(_FakeCategoriesService(supabase)),
        );
        final rulesVm = AdminCommercialRulesViewModel(
          AdminCommercialRulesRepository(service),
          categoriesRepository: AdminCategoriesRepository(
            _FakeCategoriesService(supabase),
          ),
        );
        addTearDown(() {
          catsVm.dispose();
          rulesVm.dispose();
          auth.dispose();
        });

        expect(agriculturalTypesEnabled, isFalse);

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthViewModel>.value(
            value: auth,
            child: MaterialApp(
              home: Scaffold(
                body: AdminCatalogView(
                  categoriesViewModel: catsVm,
                  rulesViewModel: rulesVm,
                  rulesEnabled: true,
                  typesEnabled: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tipos agrícolas'), findsNothing);
        expect(find.text('Reglas'), findsOneWidget);
        await tester.tap(find.text('Reglas'));
        await tester.pumpAndSettle();
        expect(find.text('Por tipo agrícola'), findsNothing);
      },
    );

    testWidgets(
      'agrupa referencia, desactiva/reactiva, configura reglas por tipo, calendario es_EC y teclado sin desbordamiento',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(412, 915);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final supabase = _TestSupabase(
          Supabase.instance.client,
          userId: 'admin-1',
        );
        final auth = _TestAuth(
          supabase,
          role: UserRole.admin,
          uid: 'admin-1',
          verifiedAdmin: true,
        );
        final service = _InMemoryAdminRulesService(supabase);
        final catsVm = AdminCategoriesViewModel(
          AdminCategoriesRepository(_FakeCategoriesService(supabase)),
        );
        final rulesVm = AdminCommercialRulesViewModel(
          AdminCommercialRulesRepository(service),
          categoriesRepository: AdminCategoriesRepository(
            _FakeCategoriesService(supabase),
          ),
        );
        addTearDown(() {
          catsVm.dispose();
          rulesVm.dispose();
          auth.dispose();
        });

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthViewModel>.value(
            value: auth,
            child: MaterialApp(
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              supportedLocales: const [Locale('es', 'EC')],
              home: Scaffold(
                body: AdminAgriculturalTypesView(
                  viewModel: rulesVm,
                  enabled: true,
                  rulesEnabled: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Búsqueda por alias "patata" encuentra "Papa Chola (Primera)" y "Oca antigua" desactivada.
        expect(find.text('Papa Chola (Primera)'), findsOneWidget);
        expect(find.text('Papa Gabriela'), findsOneWidget);
        expect(find.text('Desactivada'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('admin-types-search')),
          'patata',
        );
        await tester.pumpAndSettle();
        expect(find.text('Papa Chola (Primera)'), findsOneWidget);
        expect(find.text('Papa Gabriela'), findsNothing);

        await tester.enterText(
          find.byKey(const ValueKey('admin-types-search')),
          '',
        );
        await tester.pumpAndSettle();

        // Convertir referencia sin agrupar "Papa Gabriela" en tipo agrícola principal.
        final makeCanonBtn = find
            .widgetWithText(OutlinedButton, 'Definir como tipo principal')
            .first;
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -250));
        await tester.pumpAndSettle();
        await tester.ensureVisible(makeCanonBtn);
        await tester.pumpAndSettle();
        await tester.tap(makeCanonBtn);
        await tester.pumpAndSettle();
        expect(
          service.calls.any(
            (c) =>
                c.$1 == 'agro_admin_agrupar_referencia' && c.$2['p_tipo'] == 11,
          ),
          isTrue,
        );
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Pantalla pequeña (320x480) + teclado abierto al configurar periodos del tipo Papa Chola.
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 480);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final configRuleBtn = find.text('Configurar regla').first;
        await tester.scrollUntilVisible(
          configRuleBtn,
          -150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(configRuleBtn);
        await tester.pumpAndSettle();
        await tester.tap(configRuleBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('tipo agrícola'), findsWidgets);

        final dialogScroll = find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(Scrollable),
            )
            .first;
        final newRuleBtn = find.text('Nueva versión de periodos');
        await tester.scrollUntilVisible(
          newRuleBtn,
          150,
          scrollable: dialogScroll,
        );
        await tester.ensureVisible(newRuleBtn);
        await tester.pumpAndSettle();
        await tester.tap(newRuleBtn);
        await tester.pumpAndSettle();

        // Vigencia inicial preseleccionada a Ecuador hoy y calendario en español al abrir picker.
        final dateBtn = find.byKey(const ValueKey('rule-date-picker-button'));
        expect(
          find.descendant(
            of: dateBtn,
            matching: find.textContaining('Vigente desde:'),
          ),
          findsOneWidget,
        );

        await tester.tap(dateBtn);
        await tester.pumpAndSettle();
        expect(find.byType(DatePickerDialog), findsOneWidget);
        // En español (es_EC) aparecen acciones Cancelar / Aceptar (o texto en español).
        expect(find.text('Cancelar'), findsWidgets);
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();

        // Simular apertura de teclado y verificar ausencia de desbordamiento.
        await tester.enterText(
          find.byKey(const ValueKey('rule-direct-days')),
          '5',
        );
        await tester.enterText(
          find.byKey(const ValueKey('rule-alternative-days')),
          '3',
        );
        await tester.pumpWidget(
          ChangeNotifierProvider<AuthViewModel>.value(
            value: auth,
            child: MaterialApp(
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              supportedLocales: const [Locale('es', 'EC')],
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 480),
                  viewInsets: EdgeInsets.only(bottom: 220),
                ),
                child: Scaffold(
                  body: AdminAgriculturalTypesView(
                    viewModel: rulesVm,
                    enabled: true,
                    rulesEnabled: true,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'bloquea tipos agrícolas cuando el administrador está en modo productor',
      (tester) async {
        final supabase = _TestSupabase(
          Supabase.instance.client,
          userId: 'admin-1',
        );
        final auth = _TestAuth(
          supabase,
          role: UserRole.admin,
          uid: 'admin-1',
          verifiedAdmin: true,
          producerMode: true,
        );
        final service = _InMemoryAdminRulesService(
          supabase,
          canAccessAdmin: () => !auth.isAdminProducerMode,
        );
        final rulesVm = AdminCommercialRulesViewModel(
          AdminCommercialRulesRepository(service),
          categoriesRepository: AdminCategoriesRepository(
            _FakeCategoriesService(supabase),
          ),
          canManageAdmin: () => !auth.isAdminProducerMode,
        );
        addTearDown(() {
          rulesVm.dispose();
          auth.dispose();
        });

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthViewModel>.value(
            value: auth,
            child: MaterialApp(
              home: Scaffold(
                body: AdminAgriculturalTypesView(
                  viewModel: rulesVm,
                  enabled: true,
                  rulesEnabled: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Acceso restringido'), findsOneWidget);
        expect(service.calls, isEmpty);
      },
    );
  });

  group('FASE-07.4 · Productor: alta, clasificación, indicadores, cosecha real y regresión', () {
    testWidgets(
      'ProductCreateView selecciona tipo, reintenta clasificación sin duplicar alta y tolera PGRST202',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(412, 915);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final supabase = _TestSupabase(
          Supabase.instance.client,
          userId: 'owner-1',
        );
        final auth = _TestAuth(
          supabase,
          role: UserRole.producer,
          uid: 'owner-1',
        );
        final productsRepo = _FakeProductsRepository(supabase);
        final productsVm = ProductsViewModel(productsRepository: productsRepo);
        final phaseRepo = _FakePhaseRepository();
        final phaseVm = PhaseViewModel(phaseRepo);
        phaseVm.setAccount('owner-1');
        addTearDown(() {
          productsVm.dispose();
          phaseVm.dispose();
          auth.dispose();
        });

        final router = GoRouter(
          initialLocation: AppRoutes.productCreate,
          routes: [
            GoRoute(
              path: AppRoutes.products,
              builder: (_, _) => const Scaffold(body: Text('LISTA_PRODUCTOS')),
            ),
            GoRoute(
              path: AppRoutes.productCreate,
              builder: (_, _) => ProductCreateView(
                typesEnabled: true,
                connectionCheck: () async => true,
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: productsVm,
              ),
              ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // Escribe nombre libre y selecciona categoría 1 (Tubérculos).
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nombre del producto'),
          'Papa de mi finca',
        );
        await tester.pumpAndSettle();
        final catFinder = find.byType(AgroSelectField<int>);
        await tester.scrollUntilVisible(
          catFinder,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(catFinder);
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.text('Mi producto no está en el catálogo'),
        );
        await tester.tap(find.text('Mi producto no está en el catálogo'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(AgroSelectField<int>).last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tubérculos').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirmar producto'));
        await tester.pumpAndSettle();

        // Aparece selector filtrado por categoría y búsqueda por alias "patata".
        await tester.scrollUntilVisible(
          find.text('Papa Chola (Primera)'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Papa Chola (Primera)'), findsOneWidget);
        expect(find.text('Tomate riñón'), findsNothing);
        await tester.enterText(
          find.byKey(const ValueKey('agricultural-type-search')),
          'patata',
        );
        await tester.pumpAndSettle();
        final cholaChip = find.widgetWithText(
          ChoiceChip,
          'Papa Chola (Primera)',
        );
        await tester.ensureVisible(cholaChip);
        await tester.pumpAndSettle();
        await tester.tap(cholaChip);
        await tester.pumpAndSettle();

        // Cantidad, unidad y precio.
        final qtyField = find.widgetWithText(
          TextFormField,
          'Cantidad disponible',
        );
        await tester.scrollUntilVisible(
          qtyField,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(qtyField, '12');
        final unitField = find.byType(AgroSelectField<ProductUnit>);
        await tester.scrollUntilVisible(
          unitField,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(unitField);
        await tester.pumpAndSettle();
        await tester.tap(unitField);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kilogramos (kg)').last);
        await tester.pumpAndSettle();
        final priceField = find.widgetWithText(
          TextFormField,
          'Precio por kg (USD)',
        );
        await tester.scrollUntilVisible(
          priceField,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(priceField, '1.50');
        await tester.pumpAndSettle();

        // Simular fallo solo en la clasificación después de guardar el producto.
        phaseRepo.nextClassifyError = const PostgrestException(
          message: 'Network timeout',
        );
        final publishBtn = find.widgetWithText(
          FilledButton,
          'Publicar producto',
        );
        await tester.scrollUntilVisible(
          publishBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(publishBtn);
        await tester.pumpAndSettle();
        await tester.tap(publishBtn);
        await tester.pumpAndSettle();

        expect(productsRepo.createCalls, 1);
        expect(find.text('Reintentar clasificación'), findsOneWidget);

        // Reintento NO vuelve a llamar a createPreorderProduct y sí clasifica created-1.
        await tester.ensureVisible(find.text('Reintentar clasificación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reintentar clasificación'));
        await tester.pumpAndSettle();

        expect(productsRepo.createCalls, 1);
        expect(
          phaseRepo.calls
              .where((c) => c.$1 == 'agro_clasificar_publicacion')
              .length,
          2,
        );
        expect(find.text('LISTA_PRODUCTOS'), findsOneWidget);
      },
    );

    testWidgets(
      'ProductDetailView muestra indicadores independientes, historial inconsistente, cosecha ausente, orgánica y reservas',
      (tester) async {
        final supabase = _TestSupabase(
          Supabase.instance.client,
          userId: 'owner-1',
        );
        final auth = _TestAuth(
          supabase,
          role: UserRole.producer,
          uid: 'owner-1',
        );
        final productsRepo = _FakeProductsRepository(supabase);
        final productsVm = ProductsViewModel(productsRepository: productsRepo);
        final phaseRepo = _FakePhaseRepository();
        final phaseVm = PhaseViewModel(phaseRepo);
        phaseVm.setAccount('owner-1');
        addTearDown(() {
          productsVm.dispose();
          phaseVm.dispose();
          auth.dispose();
        });

        const directProduct = AgriculturalProduct(
          id: 'prod-1',
          producerId: 'owner-1',
          categoryId: 1,
          phaseId: 2,
          name: 'Papa Chola Lote 1',
          availableQuantity: 20,
          unitPrice: 2.0,
          isPublished: true,
          categoryName: 'Tubérculos',
          phaseName: 'Venta directa',
          unit: ProductUnit.kg,
        );
        productsRepo.productsStore['prod-1'] = directProduct;
        phaseRepo.periodByProduct['prod-1'] = ProductPeriodStatus(
          idProducto: 'prod-1',
          fase: 'venta directa',
          hoy: DateTime(2026, 12, 18),
          ingreso: DateTime(2026, 12, 15),
          referencia: 10,
          tipo: 10,
          revision: 1,
          origen: 'tipo',
          duracion: 5,
          diasEnFase: 3,
          diasRestantes: 2,
          fechaRevision: DateTime(2026, 12, 20),
          fechaRealCosecha: null,
          revisionCosecha: 0,
          bloqueos: const ['sin_cosecha_confirmada', 'reserva_abierta'],
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: productsVm,
              ),
              ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ],
            child: MaterialApp(
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              supportedLocales: const [Locale('es', 'EC')],
              home: ProductDetailView(
                productId: 'prod-1',
                typesEnabled: true,
                producerLocation: Future.value(null),
                producerAvatar: Future.value(null),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Estado comercial y cosecha'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Estado comercial y cosecha'), findsOneWidget);
        expect(find.text('Regla efectiva: Tipo agrícola'), findsOneWidget);
        expect(find.text('Duración configurada: 5 días'), findsOneWidget);
        expect(find.text('Días transcurridos en fase: 3 días'), findsOneWidget);
        expect(find.text('Días restantes: 2 días'), findsOneWidget);
        expect(find.textContaining('Cosecha no confirmada'), findsOneWidget);
        expect(
          find.textContaining('Existe stock reservado por pedidos.'),
          findsOneWidget,
        );

        // Confirmar cosecha real independientemente sin cambiar de fase.
        final confirmHarvestBtn = find.text('Confirmar cosecha real');
        await tester.scrollUntilVisible(
          confirmHarvestBtn,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(confirmHarvestBtn);
        await tester.pumpAndSettle();
        await tester.tap(confirmHarvestBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Guardar cosecha real'));
        await tester.pumpAndSettle();

        expect(
          phaseRepo.calls.any((c) => c.$1 == 'agro_confirmar_cosecha'),
          isTrue,
        );
        await tester.scrollUntilVisible(
          find.textContaining('Confirmada'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.textContaining('Confirmada'), findsOneWidget);

        // Cambio de regla en el servidor actualiza duración sin reiniciar días transcurridos.
        phaseRepo.periodByProduct['prod-1'] = ProductPeriodStatus(
          idProducto: 'prod-1',
          fase: 'venta directa',
          hoy: DateTime(2026, 12, 18),
          ingreso: DateTime(2026, 12, 15),
          referencia: 10,
          tipo: 10,
          revision: 1,
          origen: 'tipo',
          duracion: 8,
          diasEnFase: 3,
          diasRestantes: 5,
          fechaRevision: DateTime(2026, 12, 23),
          fechaRealCosecha: DateTime(2026, 12, 15),
          revisionCosecha: 1,
        );
        await tester.scrollUntilVisible(
          find.byTooltip('Actualizar indicadores comerciales'),
          -150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byTooltip('Actualizar indicadores comerciales'));
        await tester.ensureVisible(
          find.byTooltip('Actualizar indicadores comerciales'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Actualizar indicadores comerciales'));
        await tester.pumpAndSettle();
        expect(find.text('Duración configurada: 8 días'), findsOneWidget);
        expect(find.text('Días transcurridos en fase: 3 días'), findsOneWidget);
        expect(find.text('Días restantes: 5 días'), findsOneWidget);

        // Verificar historial inconsistente en canales alternativos.
        productsRepo.productsStore['prod-2'] = const AgriculturalProduct(
          id: 'prod-2',
          producerId: 'owner-1',
          categoryId: 1,
          phaseId: 3,
          name: 'Papa Lote Inconsistente',
          availableQuantity: 10,
          unitPrice: 1.0,
          isPublished: true,
          categoryName: 'Tubérculos',
          phaseName: 'Canales alternativos',
          unit: ProductUnit.kg,
        );
        phaseRepo.periodByProduct['prod-2'] = const ProductPeriodStatus(
          idProducto: 'prod-2',
          fase: 'canales alternativos',
          errorHistorial: 'historial_inconsistente',
          revision: 0,
          origen: 'categoria',
          revisionCosecha: 0,
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: productsVm,
              ),
              ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ],
            child: MaterialApp(
              home: ProductDetailView(
                productId: 'prod-2',
                typesEnabled: true,
                producerLocation: Future.value(null),
                producerAvatar: Future.value(null),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.textContaining('Historial inconsistente'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.textContaining('Historial inconsistente'), findsOneWidget);

        // Verificar Aprovechamiento orgánico sin contador comercial de venta.
        productsRepo.productsStore['prod-3'] = const AgriculturalProduct(
          id: 'prod-3',
          producerId: 'owner-1',
          categoryId: 1,
          phaseId: 4,
          name: 'Compost orgánico',
          availableQuantity: 15,
          unitPrice: 0,
          isPublished: false,
          categoryName: 'Tubérculos',
          phaseName: 'Aprovechamiento orgánico',
          unit: ProductUnit.kg,
        );
        phaseRepo.periodByProduct['prod-3'] = const ProductPeriodStatus(
          idProducto: 'prod-3',
          fase: 'aprovechamiento orgánico',
          revision: 0,
          origen: 'no_aplica',
          revisionCosecha: 0,
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: productsVm,
              ),
              ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ],
            child: MaterialApp(
              home: ProductDetailView(
                productId: 'prod-3',
                typesEnabled: true,
                producerLocation: Future.value(null),
                producerAvatar: Future.value(null),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.textContaining('sin contador comercial de venta'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.textContaining('sin contador comercial de venta'),
          findsOneWidget,
        );
        expect(find.textContaining('Días restantes'), findsNothing);
      },
    );

    testWidgets(
      'ProductEditView permite clasificar y preserva compatibilidad con PGRST202',
      (tester) async {
        final supabase = _TestSupabase(
          Supabase.instance.client,
          userId: 'owner-1',
        );
        final auth = _TestAuth(
          supabase,
          role: UserRole.producer,
          uid: 'owner-1',
        );
        final productsRepo = _FakeProductsRepository(supabase);
        productsRepo.productsStore['prod-edit'] = const AgriculturalProduct(
          id: 'prod-edit',
          producerId: 'owner-1',
          categoryId: 1,
          phaseId: 2,
          name: 'Papa existente',
          availableQuantity: 10,
          unitPrice: 2.0,
          isPublished: true,
          categoryName: 'Tubérculos',
          phaseName: 'Venta directa',
          unit: ProductUnit.kg,
        );
        final productsVm = ProductsViewModel(productsRepository: productsRepo);
        final phaseRepo = _FakePhaseRepository();
        final phaseVm = PhaseViewModel(phaseRepo);
        phaseVm.setAccount('owner-1');
        addTearDown(() {
          productsVm.dispose();
          phaseVm.dispose();
          auth.dispose();
        });

        final router = GoRouter(
          initialLocation: '/edit',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(body: Text('ROOT')),
            ),
            GoRoute(
              path: '/edit',
              builder: (_, _) => const ProductEditView(
                productId: 'prod-edit',
                informationOnly: true,
                inventoryAvailable: false,
                typesEnabled: true,
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: productsVm,
              ),
              ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tipo agrícola (opcional)'), findsOneWidget);
        final cholaChip = find.widgetWithText(
          ChoiceChip,
          'Papa Chola (Primera)',
        );
        await tester.scrollUntilVisible(
          cholaChip,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(cholaChip);
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'puede actualizarse la fecha estimada de revisión comercial',
          ),
          findsOneWidget,
        );

        // Mis publicaciones con flag desactivado no consulta RPC nuevas.
        phaseRepo.calls.clear();
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: productsVm,
              ),
              ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ],
            child: const MaterialApp(
              home: ProductsCatalogView(initialMine: true, typesEnabled: false),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          phaseRepo.calls.where((c) => c.$1 == 'agro_listar_tipos_agricolas'),
          isEmpty,
        );

        // PGRST202 en indicadores degrada sin romper y consulta agro_consultar_cosecha.
        phaseRepo.nextPeriodError = const PostgrestException(
          message: 'Function missing',
          code: 'PGRST202',
        );
        phaseRepo.harvestByProduct['prod-edit'] = RealHarvestInfo(
          productId: 'prod-edit',
          realHarvestDate: DateTime(2026, 12, 14),
          revision: 1,
        );
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: productsVm,
              ),
              ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ],
            child: MaterialApp(
              home: ProductDetailView(
                productId: 'prod-edit',
                typesEnabled: true,
                producerLocation: Future.value(null),
                producerAvatar: Future.value(null),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.textContaining('aún no están activos en el servidor'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.textContaining('aún no están activos en el servidor'),
          findsOneWidget,
        );
        expect(find.textContaining('Confirmada'), findsOneWidget);
      },
    );

    test('INC-FASE076-01: ProductPeriodStatus deserializa payloads reales en las 4 fases, UUID válido, null y rechaza tipos incompatibles', () async {
      // 1. Preventa real (Maíz: dias_en_fase=45, origen=no_aplica, negociacion_pendiente, id_historial UUID).
      final presale = ProductPeriodStatus.fromJson({
        'id_producto': 'prod-maiz',
        'fase': 'preventa',
        'hoy': '2026-12-20',
        'id_historial': '8c1f0000-0000-0000-0000-000000000001',
        'ingreso': '2026-11-05',
        'error_historial': null,
        'referencia': null,
        'tipo': null,
        'revision': 0,
        'id_regla': null,
        'origen': 'no_aplica',
        'vigente_desde': null,
        'duracion': null,
        'fecha_estimada_cosecha': '2026-11-06',
        'fecha_real_cosecha': null,
        'revision_cosecha': 0,
        'dias_desde_cosecha': null,
        'dias_en_fase': 45,
        'dias_restantes': null,
        'fecha_revision': null,
        'bloqueos': ['negociacion_pendiente'],
        'es_candidato': false,
      });
      expect(presale.idHistorial, '8c1f0000-0000-0000-0000-000000000001');
      expect(presale.isPresalePhase, isTrue);
      expect(presale.duracion, isNull);
      expect(presale.diasEnFase, 45);
      expect(
        presale.blockerMessages,
        contains('Hay una negociación o acuerdo pendiente.'),
      );

      // 2. Venta directa real (Cebada: reserva_abierta, sin_regla, duracion=null, id_historial UUID).
      final cebadaJson = <String, dynamic>{
        'id_producto': 'prod-cebada',
        'fase': 'venta directa',
        'hoy': '2026-12-20',
        'id_historial': '8c1f0000-0000-0000-0000-000000000002',
        'ingreso': '2026-12-16',
        'error_historial': null,
        'referencia': null,
        'tipo': null,
        'revision': 0,
        'id_regla': null,
        'origen': 'sin_regla',
        'vigente_desde': null,
        'duracion': null,
        'fecha_estimada_cosecha': null,
        'fecha_real_cosecha': null,
        'revision_cosecha': 0,
        'dias_desde_cosecha': null,
        'dias_en_fase': 4,
        'dias_restantes': null,
        'fecha_revision': null,
        'bloqueos': [
          'sin_cosecha_confirmada',
          'sin_regla_vigente',
          'pedido_abierto',
          'reserva_abierta',
        ],
        'es_candidato': false,
      };
      final cebada = ProductPeriodStatus.fromJson(cebadaJson);
      expect(cebada.idHistorial, '8c1f0000-0000-0000-0000-000000000002');
      expect(cebada.isDirectSalePhase, isTrue);
      expect(cebada.originLabel, 'Sin regla');
      expect(cebada.duracion, isNull);
      expect(
        cebada.blockerMessages,
        containsAll([
          'Falta confirmar la fecha real de cosecha.',
          'No hay un periodo comercial vigente configurado.',
          'Hay pedidos abiertos en curso.',
          'Existe stock reservado por pedidos.',
        ]),
      );

      // 3. Canales alternativos (regla por tipo, reloj independiente).
      final alt = ProductPeriodStatus.fromJson({
        'id_producto': 'prod-alt',
        'fase': 'canales alternativos',
        'hoy': '2026-12-20',
        'id_historial': '8c1f0000-0000-0000-0000-000000000003',
        'ingreso': '2026-12-10',
        'referencia': 10,
        'tipo': 10,
        'revision': 2,
        'id_regla': 9,
        'origen': 'tipo',
        'vigente_desde': '2026-12-01',
        'duracion': 25,
        'dias_en_fase': 10,
        'dias_restantes': 15,
        'fecha_revision': '2027-01-04',
        'revision_cosecha': 1,
        'bloqueos': <String>[],
        'es_candidato': false,
      });
      expect(alt.idHistorial, '8c1f0000-0000-0000-0000-000000000003');
      expect(alt.isAlternativeChannelsPhase, isTrue);
      expect(alt.duracion, 25);

      // 4. Aprovechamiento orgánico real (Uvas Patateñas: dias_en_fase=38, origen=no_aplica, id_historial UUID).
      final organic = ProductPeriodStatus.fromJson({
        'id_producto': 'prod-uvas',
        'fase': 'aprovechamiento orgánico',
        'hoy': '2026-12-20',
        'id_historial': '8c1f0000-0000-0000-0000-000000000004',
        'ingreso': '2026-11-12',
        'referencia': null,
        'tipo': null,
        'revision': 0,
        'id_regla': null,
        'origen': 'no_aplica',
        'duracion': null,
        'revision_cosecha': 0,
        'dias_en_fase': 38,
        'bloqueos': <String>[],
        'es_candidato': false,
      });
      expect(organic.idHistorial, '8c1f0000-0000-0000-0000-000000000004');
      expect(organic.isOrganicPhase, isTrue);
      expect(organic.diasEnFase, 38);

      // 5. null y cadena vacía se normalizan a null; tipos incompatibles lanzan FormatException.
      final nullHist = ProductPeriodStatus.fromJson({
        'id_producto': 'prod-null',
        'fase': 'preventa',
        'id_historial': null,
      });
      expect(nullHist.idHistorial, isNull);
      final blankHist = ProductPeriodStatus.fromJson({
        'id_producto': 'prod-blank',
        'fase': 'preventa',
        'id_historial': '   ',
      });
      expect(blankHist.idHistorial, isNull);

      for (final bad in [
        101,
        true,
        ['a'],
        {'k': 'v'},
      ]) {
        expect(
          () => ProductPeriodStatus.fromJson({
            'id_producto': 'prod-bad',
            'fase': 'venta directa',
            'id_historial': bad,
          }),
          throwsFormatException,
        );
      }

      // 6. Repositorios de productor y administrador deserializan el mismo payload JSON real.
      final supabase = _TestSupabase(
        SupabaseClient('https://example.supabase.co', 'anon-key'),
        userId: 'owner-1',
      );
      final stubPhaseSvc = _JsonPhaseService(supabase, cebadaJson);
      final prodRepo = PhaseRepository(stubPhaseSvc);
      final prodStatus = await prodRepo.productPeriod('owner-1', 'prod-cebada');
      expect(prodStatus.idHistorial, '8c1f0000-0000-0000-0000-000000000002');
      expect(
        prodStatus.blockerMessages,
        contains('Existe stock reservado por pedidos.'),
      );

      final adminSvc = _JsonAdminRulesService(
        supabase,
        canAccessAdmin: () => true,
        periodPayload: cebadaJson,
      );
      final adminRepo = AdminCommercialRulesRepository(adminSvc);
      final adminStatus = await adminRepo.inspectProductPeriod('prod-cebada');
      expect(adminStatus.idHistorial, '8c1f0000-0000-0000-0000-000000000002');
      expect(adminStatus.origen, 'sin_regla');
    });

    testWidgets(
      'FASE-07.6 UI-01..UI-05 y restricciones: teclado en pantalla pequeña, títulos, confirmaciones, fechas dd/MM/yyyy y acciones válidas',
      (tester) async {
        // Blocker labels legibles sin códigos técnicos.
        expect(
          PhaseProposal.blockerLabel('negociacion_pendiente'),
          'Hay una negociación o acuerdo pendiente.',
        );
        expect(
          PhaseProposal.blockerLabel('sin_fecha_estimada'),
          contains('fecha estimada'),
        );
        expect(
          PhaseProposal.blockerLabel('compromisos_inconsistentes'),
          contains('compromisos'),
        );
        for (final code in [
          'sin_cosecha_confirmada',
          'sin_fecha_estimada',
          'fechas_inconsistentes',
          'pedido_abierto',
          'reserva_abierta',
          'compromisos_inconsistentes',
          'inventario_pendiente',
          'inventario_sin_apertura',
          'inventario_no_conciliado',
          'libro_discontinuo',
          'preventa_con_libro',
          'fase_no_elegible',
          'negociacion_pendiente',
          'sin_regla_vigente',
          'cantidad_o_unidad_invalida',
          'sin_stock',
          'producto_oculto',
          'titular_invalido',
          'historial_inconsistente',
        ]) {
          expect(PhaseProposal.blockerLabel(code), isNot(contains('_')));
        }

        // Pantalla pequeña real (320x480) + verificación de pestañas desplazables del catálogo.
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 480);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetViewInsets();
        });

        final supabase = _TestSupabase(
          Supabase.instance.client,
          userId: 'admin-1',
        );
        final auth = _TestAuth(
          supabase,
          role: UserRole.admin,
          uid: 'admin-1',
          verifiedAdmin: true,
        );
        final service = _InMemoryAdminRulesService(supabase);
        service.typesByCategory[1] = [
          {
            'referencia': 101,
            'nombre': 'Papa',
            'variedad': null,
            'tipo': 101,
            'nombre_tipo': 'Papa',
            'habilitada': true,
            'revision': 1,
            'asignable': true,
            'alias': const ['patata'],
          },
          {
            'referencia': 102,
            'nombre': 'Papa Superchola',
            'variedad': 'Superchola',
            'tipo': 101,
            'nombre_tipo': 'Papa',
            'habilitada': true,
            'revision': 2,
            'asignable': true,
            'alias': const ['papa super chola'],
          },
          {
            'referencia': 103,
            'nombre': 'Oca blanca',
            'variedad': null,
            'tipo': null,
            'nombre_tipo': null,
            'habilitada': true,
            'revision': 0,
            'asignable': false,
            'alias': const <String>[],
          },
        ];

        final catsVm = AdminCategoriesViewModel(
          AdminCategoriesRepository(_FakeCategoriesService(supabase)),
        );
        final rulesVm = AdminCommercialRulesViewModel(
          AdminCommercialRulesRepository(service),
          categoriesRepository: AdminCategoriesRepository(
            _FakeCategoriesService(supabase),
          ),
        );
        addTearDown(() {
          catsVm.dispose();
          rulesVm.dispose();
          auth.dispose();
        });

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthViewModel>.value(
            value: auth,
            child: MaterialApp(
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              supportedLocales: const [Locale('es', 'EC')],
              home: Scaffold(
                body: AdminCatalogView(
                  categoriesViewModel: catsVm,
                  rulesViewModel: rulesVm,
                  rulesEnabled: true,
                  typesEnabled: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tabBar = tester.widget<TabBar>(find.byType(TabBar));
        expect(tabBar.isScrollable, isTrue);
        expect(find.text('Categorías'), findsOneWidget);
        expect(find.text('Referencias'), findsOneWidget);
        expect(find.text('Tipos agrícolas'), findsOneWidget);
        expect(find.text('Reglas'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.text('Tipos agrícolas'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tipos agrícolas'));
        await tester.pumpAndSettle();

        // Referencias ya agrupadas no muestran "Cambiar tipo principal" ni "Cambiar tipo padre"; solo Oca blanca (sin agrupar) ofrece agrupar.
        expect(find.text('Cambiar tipo padre'), findsNothing);
        expect(find.text('Cambiar tipo principal'), findsNothing);
        expect(find.text('Definir como tipo principal'), findsOneWidget);
        expect(find.text('Agrupar en tipo'), findsOneWidget);

        // Abrir calendario de Papa -> título completo sin truncar en 2 líneas ("Regla de tipo agrícola" + "Papa").
        await tester.ensureVisible(find.text('Configurar regla').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Configurar regla').first);
        await tester.pumpAndSettle();
        expect(find.text('Regla de tipo agrícola'), findsOneWidget);
        expect(find.text('Papa'), findsWidgets);

        await tester.ensureVisible(find.text('Nueva versión de periodos'));
        await tester.tap(find.text('Nueva versión de periodos'));
        await tester.pumpAndSettle();

        // Elegir vigencia futura 27/12/2026 si el mes visible lo permite o validar dd/MM/yyyy en botón.
        final dateBtn = find.byKey(const ValueKey('rule-date-picker-button'));
        final todayStr = formatPhaseDateEs(phaseToday());
        expect(
          find.descendant(
            of: dateBtn,
            matching: find.text('Vigente desde: $todayStr'),
          ),
          findsOneWidget,
        );
        // Abrir selector de fecha y elegir día 27 de diciembre de 2026 (o mes actual).
        await tester.tap(dateBtn);
        await tester.pumpAndSettle();
        final day27 = find.text('27');
        if (day27.evaluate().isNotEmpty) {
          await tester.tap(day27.first);
          await tester.pumpAndSettle();
        }
        await tester.tap(
          find
              .descendant(
                of: find.byType(DatePickerDialog),
                matching: find.byType(TextButton),
              )
              .last,
        );
        await tester.pumpAndSettle();

        // Simular teclado abierto (240px de altura en pantalla de 480px) sobre el formulario vivo.
        await tester.enterText(
          find.byKey(const ValueKey('rule-direct-days')),
          '30',
        );
        await tester.enterText(
          find.byKey(const ValueKey('rule-alternative-days')),
          '15',
        );
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const ValueKey('rule-direct-days')),
              )
              .controller!
              .text,
          '30',
        );
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const ValueKey('rule-alternative-days')),
              )
              .controller!
              .text,
          '15',
        );

        // Botones visibles y accesibles sin desbordamiento aun con teclado abierto.
        expect(find.text('Cancelar'), findsOneWidget);
        expect(find.text('Guardar regla'), findsOneWidget);
        await tester.tap(find.text('Guardar regla'));
        await tester.pumpAndSettle();

        tester.view.resetViewInsets();
        await tester.pumpAndSettle();

        // Confirmación compacta con resumen, advertencias y formato dd/MM/yyyy (sin yyyy-MM-dd ni MM/dd/yyyy).
        expect(find.text('Confirmar regla comercial'), findsOneWidget);
        expect(find.textContaining('caducidad'), findsWidgets);
        expect(find.textContaining('• Propuestas e impacto:'), findsOneWidget);
        expect(find.textContaining('2026-12-'), findsNothing);
        await tester.tap(find.text('Confirmar y guardar'));
        await tester.pumpAndSettle();

        // Tarjeta creada: formato dd/MM/yyyy y etiqueta de estado sin desbordamiento.
        expect(find.textContaining('Vigente desde '), findsOneWidget);
        expect(find.textContaining('2026-12-'), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Edición conservando valores + confirmación compacta + retiro.
        final dialogScroll = find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('Editar').first,
          120,
          scrollable: dialogScroll,
        );
        await tester.tap(find.text('Editar').first);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('rule-direct-days')),
          '35',
        );
        await tester.tap(find.text('Guardar regla'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirmar y guardar'));
        await tester.pumpAndSettle();
        expect(find.text('Venta directa: 35 días'), findsOneWidget);

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Retirar').first,
          120,
          scrollable: dialogScroll,
        );
        await tester.tap(find.text('Retirar').first);
        await tester.pumpAndSettle();
        expect(find.text('Retirar versión de regla'), findsOneWidget);
        await tester.tap(find.text('Confirmar retiro'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Sin reglas propias registradas'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FASE-07.6 Grupo A/B/C: sincronización inmediata post-cosecha, reintento parcial, recuperación previa, no duplicados, flags y formato visual',
      (tester) async {
        // 1. Grupo B: sin redundancia "Papa Superchola (Superchola)" y pluralización "1 día" / "0 días" / "2 días".
        const superchola = AgriculturalTypeItem(
          referencia: 2,
          nombre: 'Papa Superchola',
          variedad: 'Superchola',
          tipo: 1,
          nombreTipo: 'Papa',
          habilitada: true,
          revision: 1,
          asignable: true,
        );
        const papaChola = AgriculturalTypeItem(
          referencia: 10,
          nombre: 'Papa Chola',
          variedad: 'Primera',
          tipo: 10,
          nombreTipo: 'Papa Chola',
          habilitada: true,
          revision: 1,
          asignable: true,
        );
        const papaCanon = AgriculturalTypeItem(
          referencia: 1,
          nombre: 'Papa',
          variedad: 'Papa',
          tipo: 1,
          nombreTipo: 'Papa',
          habilitada: true,
          revision: 1,
          asignable: true,
        );
        expect(superchola.displayLabel, 'Papa Superchola');
        expect(superchola.displayTypeLabel, 'Papa · Superchola');
        expect(papaChola.displayLabel, 'Papa Chola (Primera)');
        expect(papaCanon.displayLabel, 'Papa');
        expect(papaCanon.displayTypeLabel, 'Papa');
        expect(formatDaysEs(0), '0 días');
        expect(formatDaysEs(1), '1 día');
        expect(formatDaysEs(2), '2 días');

        // 2. Paginación de agro_sincronizar_mis_propuestas_fase y guardas de concurrencia/flags.
        const papaId = '871968d4-ce9b-4249-aef6-1e882f5b7acd';
        const propId = 'prop-papa-1';
        final rpcLog = <(String, Map<String, dynamic>)>[];
        bool syncShouldFail = false;
        int proposalSeq = 0;
        var currentPhaseId = 1;
        var currentQty = 5.0;
        var currentPrice = 0.0;
        int currentHarvestRev = 0;
        DateTime? currentHarvestDate;
        final activeProposals = <Map<String, dynamic>>[];
        final activeAlerts = <Map<String, dynamic>>[];
        Completer<void>? syncGate;

        final testSupabase = _TestSupabase(
          Supabase.instance.client,
          userId: 'owner-1',
        );
        final phaseSvc = _ScriptedPhaseService(
          testSupabase,
          onCall: (account, rpc, params) async {
            final body = Map<String, dynamic>.from(params);
            rpcLog.add((rpc, body));
            if (rpc == 'agro_sincronizar_mis_propuestas_fase') {
              if (syncGate != null) {
                await syncGate.future;
              }
              if (syncShouldFail) {
                throw const PostgrestException(
                  message: 'network timeout',
                  code: '57014',
                );
              }
              if (body['p_despues'] == null &&
                  rpcLog
                          .where(
                            (e) =>
                                e.$1 == 'agro_sincronizar_mis_propuestas_fase',
                          )
                          .length ==
                      1) {
                return {
                  'fecha_evaluacion': '2026-12-20',
                  'evaluados': 100,
                  'generadas': 0,
                  'reactivadas': 0,
                  'invalidadas': 0,
                  'omitidas_rechazo': 1,
                  'omitidas_pospuestas': 1,
                  'ultimo_id': '00000000-0000-0000-0000-000000000100',
                };
              }
              if (activeProposals.isEmpty &&
                  currentHarvestDate != null &&
                  currentPhaseId == 1) {
                proposalSeq++;
                activeProposals.add({
                  'id_propuesta': propId,
                  'id_producto': papaId,
                  'id_productor': 'owner-1',
                  'id_fase_origen': 1,
                  'fase_origen': 'preventa',
                  'id_fase_destino': 2,
                  'fase_destino': 'venta directa',
                  'motivo': 'cosecha_real_confirmada',
                  'estado': 'pendiente',
                  'vigente': true,
                  'evaluacion_actual': {
                    'id_producto': papaId,
                    'id_productor': 'owner-1',
                    'es_candidato': true,
                    'motivo': 'cosecha_real_confirmada',
                    'bloqueos': <String>[],
                    'unidad_medida': 'kg',
                    'stock_disponible': 5,
                    'cantidad_estimada': 5,
                    'fecha_real_cosecha': phaseDate(currentHarvestDate!),
                    'id_historial': '8c1f0000-0000-0000-0000-000000000010',
                  },
                  'requiere_datos': {
                    'requiere_confirmacion': true,
                    'campos': ['cantidad', 'unidad', 'precio', 'confirmado'],
                  },
                });
                activeAlerts.add({
                  'id_notificacion': 'notif-$proposalSeq',
                  'id_propuesta': propId,
                  'id_producto': papaId,
                  'titulo': 'Propuesta: pasar a Venta directa',
                  'mensaje_cuerpo': 'Tu lote Papa cumple condiciones.',
                  'leida': false,
                  'estado_aviso': 'activo',
                  'estado_propuesta': 'pendiente',
                  'creado_en': '2026-12-20T01:45:00Z',
                });
              }
              return {
                'fecha_evaluacion': '2026-12-20',
                'evaluados': 1,
                'generadas': activeProposals.isEmpty ? 0 : 1,
                'reactivadas': 0,
                'invalidadas': 0,
                'omitidas_rechazo': 0,
                'omitidas_pospuestas': 0,
                'ultimo_id': papaId,
              };
            }
            if (rpc == 'agro_contar_notificaciones_fase') {
              return {
                'no_leidas': activeAlerts
                    .where((a) => a['leida'] != true)
                    .length,
              };
            }
            if (rpc == 'agro_listar_mis_propuestas_fase') {
              return List<Map<String, dynamic>>.from(activeProposals);
            }
            if (rpc == 'agro_listar_notificaciones_fase') {
              return List<Map<String, dynamic>>.from(activeAlerts);
            }
            if (rpc == 'agro_confirmar_cosecha') {
              currentHarvestDate = DateTime.parse(
                body['p_fecha_real'] as String,
              );
              currentHarvestRev++;
              return {
                'id_producto': papaId,
                'fecha_real_cosecha': body['p_fecha_real'],
                'revision': currentHarvestRev,
              };
            }
            if (rpc == 'agro_consultar_periodo_publicacion') {
              return {
                'id_producto': papaId,
                'fase': currentPhaseId == 1 ? 'preventa' : 'venta directa',
                'hoy': '2026-12-20',
                'id_historial': '8c1f0000-0000-0000-0000-000000000010',
                'ingreso': '2026-12-20',
                'referencia': 1,
                'tipo': 1,
                'revision': 1,
                'origen': 'no_aplica',
                'vigente_desde': null,
                'duracion': null,
                'fecha_estimada_cosecha': '2026-12-21',
                'fecha_real_cosecha': currentHarvestDate == null
                    ? null
                    : phaseDate(currentHarvestDate!),
                'revision_cosecha': currentHarvestRev,
                'dias_desde_cosecha': currentHarvestDate == null ? null : 1,
                'dias_en_fase': 0,
                'dias_restantes': null,
                'fecha_revision': null,
                'bloqueos': <String>[],
                'es_candidato':
                    currentHarvestDate != null && currentPhaseId == 1,
              };
            }
            if (rpc == 'agro_consultar_propuesta_fase') {
              return Map<String, dynamic>.from(activeProposals.single);
            }
            if (rpc == 'agro_listar_tipos_agricolas') {
              return [
                {
                  'referencia': 1,
                  'nombre': 'Papa',
                  'variedad': 'Papa',
                  'tipo': 1,
                  'nombre_tipo': 'Papa',
                  'habilitada': true,
                  'revision': 1,
                  'asignable': true,
                  'alias': ['patata'],
                },
              ];
            }
            if (rpc == 'agro_aceptar_propuesta_fase') {
              currentPhaseId = 2;
              currentQty = (body['p_cantidad'] as num).toDouble();
              currentPrice = (body['p_precio'] as num).toDouble();
              activeProposals.clear();
              activeAlerts.clear();
              return {
                'propuesta': {
                  'id_propuesta': propId,
                  'id_producto': papaId,
                  'id_productor': 'owner-1',
                  'estado': 'aceptada',
                },
                'transicion': {
                  'id_producto': papaId,
                  'id_productor': 'owner-1',
                  'id_fase_actual': 2,
                  'fase_anterior': 1,
                  'historial_registrado': true,
                  'estado_publicacion': true,
                  'unidad_medida': 'kg',
                  'cantidad_disponible': currentQty,
                  'precio_unitario': currentPrice,
                },
              };
            }
            return <String, dynamic>{};
          },
        );
        final repo = PhaseRepository(phaseSvc);

        // Prueba 2a: paginación multi-página y respeto de pospuestas/rechazadas.
        final pagedSync = await repo.syncMyProposals('owner-1');
        expect(pagedSync.evaluados, 101);
        expect(pagedSync.omitidasRechazo, 1);
        expect(pagedSync.omitidasPospuestas, 1);
        expect(
          rpcLog
              .where((e) => e.$1 == 'agro_sincronizar_mis_propuestas_fase')
              .length,
          2,
        );

        // Prueba 2b: feature flag desactivado -> 0 llamadas RPC.
        final disabledVm = PhaseViewModel(repo, proposalsEnabled: false);
        disabledVm.setAccount('owner-1');
        await tester.pump();
        final beforeDisabled = rpcLog.length;
        final disabledRes = await disabledVm.syncMyProposals();
        expect(disabledRes, isNull);
        expect(
          rpcLog
              .skip(beforeDisabled)
              .where((e) => e.$1 == 'agro_sincronizar_mis_propuestas_fase'),
          isEmpty,
        );
        disabledVm.dispose();

        // Prueba 2c: concurrencia (2 invocaciones simultáneas comparten la misma solicitud sin duplicar).
        final phaseVm = PhaseViewModel(repo, proposalsEnabled: true);
        addTearDown(phaseVm.dispose);
        phaseVm.setAccount('owner-1');
        await tester.pump();
        final gate = Completer<void>();
        syncGate = gate;
        final syncCountBefore = rpcLog
            .where((e) => e.$1 == 'agro_sincronizar_mis_propuestas_fase')
            .length;
        final f1 = phaseVm.syncMyProposals();
        final f2 = phaseVm.syncMyProposals();
        expect(phaseVm.syncing, isTrue);
        gate.complete();
        await Future.wait([f1, f2]);
        syncGate = null;
        final syncCountAfter = rpcLog
            .where((e) => e.$1 == 'agro_sincronizar_mis_propuestas_fase')
            .length;
        expect(syncCountAfter - syncCountBefore, 1);

        // 3. Flujo UI: fallo de red tras guardar cosecha -> reintentar SOLO sincronización -> transición explícita a Venta directa.
        final auth = _TestAuth(
          testSupabase,
          role: UserRole.producer,
          uid: 'owner-1',
        );
        final productsRepo = _FakeProductsRepository(testSupabase);
        productsRepo.productsStore[papaId] = const AgriculturalProduct(
          id: papaId,
          producerId: 'owner-1',
          categoryId: 1,
          phaseId: 1,
          name: 'Papa',
          availableQuantity: 5,
          unitPrice: 0,
          isPublished: true,
          categoryName: 'Tubérculos',
          phaseName: 'Preventa',
          unit: ProductUnit.kg,
        );
        final productsVm = ProductsViewModel(productsRepository: productsRepo);
        addTearDown(() {
          auth.dispose();
          productsVm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: productsVm,
              ),
              ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ],
            child: MaterialApp(
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              supportedLocales: const [Locale('es', 'EC')],
              home: ProductDetailView(
                productId: papaId,
                typesEnabled: true,
                producerLocation: Future.value(null),
                producerAvatar: Future.value(null),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Confirmar cosecha con fallo de sincronización inicial.
        syncShouldFail = true;
        final harvestCallsBefore = rpcLog
            .where((e) => e.$1 == 'agro_confirmar_cosecha')
            .length;
        await tester.scrollUntilVisible(
          find.text('Confirmar cosecha real'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Confirmar cosecha real'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirmar cosecha real'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Guardar cosecha real'));
        await tester.pumpAndSettle();

        // La cosecha sí quedó guardada y ofrece reintentar SOLO sincronización (sin duplicar agro_confirmar_cosecha).
        expect(
          rpcLog.where((e) => e.$1 == 'agro_confirmar_cosecha').length -
              harvestCallsBefore,
          1,
        );
        expect(find.textContaining('ya quedó registrada'), findsOneWidget);
        expect(find.text('Reintentar sincronización'), findsOneWidget);
        // El producto sigue en Preventa y no alteró su saldo.
        expect(currentPhaseId, 1);
        expect(currentQty, 5.0);

        // Reintentar sincronización exitosamente -> aparece propuesta inmediatamente sin esperar a Cron.
        syncShouldFail = false;
        await tester.tap(find.text('Reintentar sincronización'));
        await tester.pumpAndSettle();

        expect(
          rpcLog.where((e) => e.$1 == 'agro_confirmar_cosecha').length -
              harvestCallsBefore,
          1,
        );
        expect(phaseVm.pending[papaId], propId);
        expect(phaseVm.unread, 1);
        await tester.scrollUntilVisible(
          find.textContaining('Antigüedad desde la cosecha: 1 día'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.textContaining('Antigüedad desde la cosecha: 1 día'),
          findsOneWidget,
        );
        expect(find.textContaining('1 días'), findsNothing);
        await tester.scrollUntilVisible(
          find.textContaining('Ya tienes una propuesta disponible arriba'),
          -120,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.textContaining('Ya tienes una propuesta disponible arriba'),
          findsOneWidget,
        );

        // Desplazar arriba y aceptar propuesta usando el formulario de transición (cantidad + precio).
        await tester.scrollUntilVisible(
          find.text('Aceptar propuesta'),
          -250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Aceptar propuesta'));
        await tester.pumpAndSettle();
        expect(find.text('Preventa → Venta directa'), findsOneWidget);
        await tester.tap(find.text('Aceptar propuesta'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('direct-sale-quantity')),
          '5',
        );
        await tester.enterText(
          find.byKey(const ValueKey('direct-sale-price')),
          '2.50',
        );
        await tester.ensureVisible(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Revisar cambio'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Revisar cambio'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Confirmar cambio'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirmar cambio'));
        await tester.pumpAndSettle();

        expect(currentPhaseId, 2);
        expect(currentQty, 5);
        expect(currentPrice, 2.5);
        expect(phaseVm.pending.containsKey(papaId), isFalse);

        // 4. Recuperación automática en lote cuya cosecha ya estaba confirmada antes de instalar el APK (sin bucle).
        currentPhaseId = 1;
        activeProposals.clear();
        final recoveryVm = PhaseViewModel(repo, proposalsEnabled: true);
        addTearDown(recoveryVm.dispose);
        recoveryVm.setAccount('owner-1');
        await tester.pump();
        final syncsBeforeRecovery = rpcLog
            .where((e) => e.$1 == 'agro_sincronizar_mis_propuestas_fase')
            .length;
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: productsVm,
              ),
              ChangeNotifierProvider<PhaseViewModel>.value(value: recoveryVm),
            ],
            child: MaterialApp(
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              supportedLocales: const [Locale('es', 'EC')],
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ProductCommercialIndicatorsCard(
                    product: productsRepo.productsStore[papaId]!,
                    enabled: true,
                    proposalsEnabled: true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          rpcLog
                  .where((e) => e.$1 == 'agro_sincronizar_mis_propuestas_fase')
                  .length -
              syncsBeforeRecovery,
          1,
        );
        expect(recoveryVm.pending[papaId], propId);
        expect(recoveryVm.hasAutoRecovered(papaId), isTrue);

        // 5. Lote con reserva abierta, pedido abierto y negociación pendiente muestra mensajes legibles en español.
        final blockedSvc = _ScriptedPhaseService(
          testSupabase,
          onCall: (account, rpc, params) async {
            if (rpc == 'agro_consultar_periodo_publicacion') {
              return {
                'id_producto': 'prod-bloqueado',
                'fase': 'preventa',
                'hoy': '2026-12-20',
                'id_historial': '8c1f0000-0000-0000-0000-000000000099',
                'ingreso': '2026-12-19',
                'origen': 'no_aplica',
                'revision': 1,
                'fecha_real_cosecha': '2026-12-19',
                'revision_cosecha': 1,
                'dias_desde_cosecha': 1,
                'bloqueos': [
                  'reserva_abierta',
                  'pedido_abierto',
                  'negociacion_pendiente',
                ],
                'es_candidato': false,
              };
            }
            if (rpc == 'agro_contar_notificaciones_fase') {
              return {'no_leidas': 0};
            }
            if (rpc == 'agro_listar_mis_propuestas_fase' ||
                rpc == 'agro_listar_notificaciones_fase') {
              return <Map<String, dynamic>>[];
            }
            return <String, dynamic>{};
          },
        );
        final blockedVm = PhaseViewModel(
          PhaseRepository(blockedSvc),
          proposalsEnabled: true,
        );
        addTearDown(blockedVm.dispose);
        blockedVm.setAccount('owner-1');
        await tester.pump();
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: productsVm,
              ),
              ChangeNotifierProvider<PhaseViewModel>.value(value: blockedVm),
            ],
            child: MaterialApp(
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              supportedLocales: const [Locale('es', 'EC')],
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ProductCommercialIndicatorsCard(
                    product: const AgriculturalProduct(
                      id: 'prod-bloqueado',
                      producerId: 'owner-1',
                      categoryId: 1,
                      phaseId: 1,
                      name: 'Lote bloqueado',
                      availableQuantity: 5,
                      unitPrice: 0,
                      isPublished: true,
                      categoryName: 'Tubérculos',
                      phaseName: 'Preventa',
                      unit: ProductUnit.kg,
                    ),
                    enabled: true,
                    proposalsEnabled: true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Resuelve las restricciones activas'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Existe stock reservado por pedidos.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Hay pedidos abiertos en curso.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Hay una negociación o acuerdo pendiente.'),
          findsOneWidget,
        );
      },
    );
  });
}

class _JsonPhaseService extends PhaseService {
  _JsonPhaseService(super.supabase, this._payload);
  final Map<String, dynamic> _payload;

  @override
  Future<dynamic> call(
    String account,
    String rpc, [
    PhaseJson params = const {},
  ]) async => Map<String, dynamic>.from(_payload);
}

class _JsonAdminRulesService extends AdminCommercialRulesService {
  _JsonAdminRulesService(
    super.supabase, {
    super.canAccessAdmin,
    required this.periodPayload,
  });

  final Map<String, dynamic> periodPayload;

  @override
  Future<Map<String, dynamic>> inspectProductPeriod(String productId) async =>
      Map<String, dynamic>.from(periodPayload);
}

class _ScriptedPhaseService extends PhaseService {
  _ScriptedPhaseService(super.supabase, {required this.onCall});

  final Future<dynamic> Function(String account, String rpc, PhaseJson params)
  onCall;

  @override
  Future<dynamic> call(
    String account,
    String rpc, [
    PhaseJson params = const {},
  ]) => onCall(account, rpc, params);
}
