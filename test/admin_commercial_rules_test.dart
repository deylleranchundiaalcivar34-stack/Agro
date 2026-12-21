import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/theme/app_theme.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/router/app_router.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_commercial_rule.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_product.dart';
import 'package:proyecto_agro/features/admin/data/repositories/admin_categories_repository.dart';
import 'package:proyecto_agro/features/admin/data/repositories/admin_commercial_rules_repository.dart';
import 'package:proyecto_agro/features/admin/data/repositories/admin_products_repository.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_categories_service.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_commercial_rules_service.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_products_service.dart';
import 'package:proyecto_agro/features/admin/presentation/viewmodels/admin_categories_viewmodel.dart';
import 'package:proyecto_agro/features/admin/presentation/viewmodels/admin_commercial_rules_viewmodel.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_catalog_view.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_categories_view.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_commercial_rules_view.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_product_detail_view.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/models/phase_proposal.dart';

class _TestSupabase extends SupabaseService {
  _TestSupabase(this._client);
  final SupabaseClient _client;
  final String userId = 'admin-1';

  @override
  SupabaseClient get client => _client;

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  User get currentUser => User(
    id: userId,
    appMetadata: const {},
    userMetadata: const {},
    aud: 'authenticated',
    createdAt: '2026-12-01T00:00:00Z',
  );
}

class _TestAuth extends AuthViewModel {
  _TestAuth(
    SupabaseService supabase, {
    this.role = UserRole.admin,
    this.verifiedAdmin = true,
    this.producerMode = false,
  }) : super(
         supabaseService: supabase,
         profileRepository: ProfileRepository(supabaseService: supabase),
       );

  UserRole role;
  bool verifiedAdmin;
  bool producerMode;

  @override
  UserRole get selectedRole => role;

  @override
  bool get isAuthenticated => true;

  @override
  bool get isVerifiedAdministrator => verifiedAdmin;

  @override
  bool get isAdminProducerMode => producerMode;

  @override
  AdminNavigationMode get adminMode => producerMode
      ? AdminNavigationMode.producer
      : AdminNavigationMode.administrator;
}

class _FakeCategoriesService extends AdminCategoriesService {
  _FakeCategoriesService(super.supabase);

  @override
  Future<Map<String, dynamic>> fetch({required String query}) async => {
    'contadores': {'total': 2, 'con_productos': 1, 'sin_productos': 1},
    'categorias': [
      {'id': 1, 'nombre': 'Hortalizas', 'productos': 3, 'recomendaciones': 1},
      {'id': 2, 'nombre': 'Tubérculos', 'productos': 0, 'recomendaciones': 0},
    ],
  };
}

class _FakeProductsService extends AdminProductsService {
  _FakeProductsService(super.supabase);

  @override
  Future<Map<String, dynamic>> fetch({
    required String query,
    required int? category,
    required String? phase,
    required bool? visible,
    required int offset,
    required int limit,
  }) async => {
    'total': 1,
    'contadores': {
      'Preventa': 0,
      'Venta directa': 1,
      'Canales alternativos': 0,
      'Aprovechamiento orgánico': 0,
    },
    'categorias': [
      {'id': 1, 'nombre': 'Hortalizas'},
      {'id': 2, 'nombre': 'Tubérculos'},
    ],
    'productos': [
      {
        'id': 'prod-1',
        'nombre': 'Tomate orgánico',
        'productor': 'Productor Demo',
        'id_categoria': 1,
        'categoria': 'Hortalizas',
        'fase': 'Venta directa',
        'cantidad': 15,
        'unidad': 'kg',
        'precio': 2.5,
        'visible': true,
        'fotos': <String>[],
        'recomendaciones': <Map<String, dynamic>>[],
      },
    ],
  };
}

class _MemoryRulesGateway {
  final List<(String rpc, Map<String, dynamic> params)> calls = [];
  final Map<int, List<Map<String, dynamic>>> byCategory = {
    1: [
      {
        'id_regla': 10,
        'vigente_desde': '2026-12-01',
        'dias_venta_directa': 5,
        'dias_canales_alternativos': 3,
      },
    ],
    2: [],
  };
  final Map<String, List<Map<String, dynamic>>> byProduct = {
    'prod-1': [],
  };
  int _nextId = 20;
  PostgrestException? nextListError;
  Object? nextWriteError;

  AdminCommercialRulesService buildService(
    SupabaseService supabase, {
    bool Function()? canAccessAdmin,
  }) => _InMemoryRulesService(
    this,
    supabase,
    canAccessAdmin: canAccessAdmin,
  );
}

class _InMemoryRulesService extends AdminCommercialRulesService {
  _InMemoryRulesService(
    this.gateway,
    super.supabase, {
    super.canAccessAdmin,
  });

  final _MemoryRulesGateway gateway;

  @override
  Future<List<Map<String, dynamic>>> listPeriods({
    String? productId,
    int? categoryId,
  }) async {
    if (canAccessAdmin != null && !canAccessAdmin!()) {
      throw const PostgrestException(
        message: 'Se requiere administrador.',
        code: '42501',
      );
    }
    gateway.calls.add((
      'agro_admin_listar_periodos',
      {'p_producto': productId, 'p_categoria': categoryId},
    ));
    if (gateway.nextListError != null) throw gateway.nextListError!;
    if (productId != null) {
      return List<Map<String, dynamic>>.from(
        gateway.byProduct[productId] ?? const [],
      );
    }
    return List<Map<String, dynamic>>.from(
      gateway.byCategory[categoryId!] ?? const [],
    );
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
    if (canAccessAdmin != null && !canAccessAdmin!()) {
      throw const PostgrestException(
        message: 'Se requiere administrador.',
        code: '42501',
      );
    }
    final params = {
      'p_clave': key,
      'p_desde': phaseDate(effectiveFrom),
      'p_dias_venta_directa': withdraw ? null : directSaleDays,
      'p_dias_canales_alternativos': withdraw ? null : alternativeChannelsDays,
      'p_producto': productId,
      'p_categoria': categoryId,
      'p_regla_esperada': expectedRuleId,
      'p_retirar': withdraw,
    };
    gateway.calls.add(('agro_admin_configurar_periodos', params));
    if (gateway.nextWriteError != null) {
      throw gateway.nextWriteError!;
    }
    final list = productId != null
        ? gateway.byProduct.putIfAbsent(productId, () => [])
        : gateway.byCategory.putIfAbsent(categoryId!, () => []);
    if (expectedRuleId != null) {
      final idx = list.indexWhere((r) => r['id_regla'] == expectedRuleId);
      if (idx < 0) {
        throw const PostgrestException(
          message: 'Consultar la versión vigente de la regla',
          code: '40001',
        );
      }
      list.removeAt(idx);
    }
    if (withdraw) {
      return {'retirada': expectedRuleId};
    }
    final created = {
      'id_regla': gateway._nextId++,
      'vigente_desde': phaseDate(effectiveFrom),
      'dias_venta_directa': directSaleDays!,
      'dias_canales_alternativos': alternativeChannelsDays!,
    };
    list.add(created);
    return created;
  }
}

void main() {
  test('una versión asignada exige crear otra vigencia', () {
    expect(AdminCommercialRulesViewModel.mapError(const PostgrestException(
      message: 'Regla asignada', code: '55000', details: 'PLAZO_COMERCIAL_FIJADO',
    )), contains('Crea una nueva regla'));
  });
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        // ignore: deprecated_member_use
        anonKey: 'fake-anon-key',
        httpClient: MockClient((r) async => http.Response('{}', 200, request: r)),
      );
    } catch (_) {}
  });

  group('FASE-03.2 · Contratos HTTP/RPC, prioridad, validaciones e idempotencia', () {
    test('contratos HTTP listan, configuran y retiran con parámetros exactos de FASE-02.2', () async {
      final rpcCalls = <String, List<Map<String, dynamic>>>{};
      final client = SupabaseClient(
        'https://example.supabase.co',
        'fake',
        httpClient: MockClient((r) async {
          final rpc = r.url.path.split('/').last;
          final body = r.body.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(r.body) as Map<String, dynamic>;
          rpcCalls.putIfAbsent(rpc, () => []).add(body);
          if (rpc == 'agro_admin_listar_periodos') {
            return http.Response(
              jsonEncode([
                {
                  'id_regla': 5,
                  'vigente_desde': '2026-12-10',
                  'dias_venta_directa': 6,
                  'dias_canales_alternativos': 4,
                },
              ]),
              200,
              request: r,
            );
          }
          if (rpc == 'agro_admin_configurar_periodos') {
            if (body['p_retirar'] == true) {
              return http.Response(
                jsonEncode({'retirada': body['p_regla_esperada']}),
                200,
                request: r,
              );
            }
            return http.Response(
              jsonEncode({
                'id_regla': 6,
                'vigente_desde': body['p_desde'],
                'dias_venta_directa': body['p_dias_venta_directa'],
                'dias_canales_alternativos': body['p_dias_canales_alternativos'],
              }),
              200,
              request: r,
            );
          }
          return http.Response('{}', 200, request: r);
        }),
      );
      final service = AdminCommercialRulesService(_TestSupabase(client));
      final repo = AdminCommercialRulesRepository(service);

      final listed = await repo.listForCategory(1);
      expect(listed.single.id, 5);
      expect(listed.single.organicReviewDays, 10);

      final saved = await repo.savePeriod(
        key: 'k-1',
        effectiveFrom: DateTime(2026, 12, 18),
        directSaleDays: 4,
        alternativeChannelsDays: 2,
        categoryId: 1,
        expectedRuleId: 5,
      );
      expect(saved.id, 6);
      expect(rpcCalls['agro_admin_configurar_periodos']!.first, {
        'p_clave': 'k-1',
        'p_desde': '2026-12-18',
        'p_dias_venta_directa': 4,
        'p_dias_canales_alternativos': 2,
        'p_producto': null,
        'p_categoria': 1,
        'p_regla_esperada': 5,
        'p_retirar': false,
      });

      final withdrawn = await repo.withdrawPeriod(
        key: 'k-2',
        effectiveFrom: DateTime(2026, 12, 18),
        expectedRuleId: 6,
        categoryId: 1,
      );
      expect(withdrawn, 6);
      final withdrawCall = rpcCalls['agro_admin_configurar_periodos']!.last;
      expect(withdrawCall['p_retirar'], isTrue);
      expect(withdrawCall['p_dias_venta_directa'], isNull);
      expect(withdrawCall['p_dias_canales_alternativos'], isNull);
    });

    test('prioridad exacta: Producto específico > Categoría > Sin configuración (incluyendo vigencias futuras)', () {
      final today = DateTime(2026, 12, 17);
      final catRule = AdminCommercialRule(
        id: 1,
        effectiveFrom: DateTime(2026, 12, 1),
        directSaleDays: 7,
        alternativeChannelsDays: 3,
      );
      final futureProductRule = AdminCommercialRule(
        id: 2,
        effectiveFrom: DateTime(2026, 12, 25),
        directSaleDays: 2,
        alternativeChannelsDays: 2,
      );
      final activeProductRule = AdminCommercialRule(
        id: 3,
        effectiveFrom: DateTime(2026, 12, 10),
        directSaleDays: 4,
        alternativeChannelsDays: 1,
      );

      // Sin configuración alguna
      final none = AdminEffectiveRule.resolve(
        productRules: const [],
        categoryRules: const [],
        today: today,
      );
      expect(none.source, AdminEffectiveSource.none);
      expect(none.effectiveRule, isNull);

      // Excepción futura todavía no activa -> rige la categoría hoy
      final futureOnly = AdminEffectiveRule.resolve(
        productRules: [futureProductRule],
        categoryRules: [catRule],
        today: today,
      );
      expect(futureOnly.source, AdminEffectiveSource.category);
      expect(futureOnly.effectiveRule?.id, 1);
      expect(futureOnly.futureProductRules.single.id, 2);

      // Excepción vigente prevalece sobre categoría
      final productWins = AdminEffectiveRule.resolve(
        productRules: [futureProductRule, activeProductRule],
        categoryRules: [catRule],
        today: today,
      );
      expect(productWins.source, AdminEffectiveSource.product);
      expect(productWins.effectiveRule?.id, 3);
      expect(productWins.categoryRule?.id, 1);
    });

    test('valida días enteros no negativos, fecha obligatoria y suma positiva >= 1', () {
      expect(
        AdminCommercialRulesViewModel.validatePeriodInputs(
          effectiveFrom: null,
          directRaw: '5',
          alternativeRaw: '2',
        ),
        contains('fecha'),
      );
      expect(
        AdminCommercialRulesViewModel.validatePeriodInputs(
          effectiveFrom: DateTime(2026, 12, 18),
          directRaw: '-1',
          alternativeRaw: '2',
        ),
        isNotNull,
      );
      expect(
        AdminCommercialRulesViewModel.validatePeriodInputs(
          effectiveFrom: DateTime(2026, 12, 18),
          directRaw: '2.5',
          alternativeRaw: '2',
        ),
        isNotNull,
      );
      expect(
        AdminCommercialRulesViewModel.validatePeriodInputs(
          effectiveFrom: DateTime(2026, 12, 18),
          directRaw: '0',
          alternativeRaw: '0',
        ),
        contains('al menos 1'),
      );
      expect(
        AdminCommercialRulesViewModel.validatePeriodInputs(
          effectiveFrom: DateTime(2026, 12, 18),
          directRaw: '0',
          alternativeRaw: '3',
        ),
        isNull,
      );
    });

    test('reutiliza la misma p_clave al reintentar tras error de red y maneja conflicto 40001 / PGRST202', () async {
      final gw = _MemoryRulesGateway();
      final testSupabase = _TestSupabase(Supabase.instance.client);
      final vm = AdminCommercialRulesViewModel(
        AdminCommercialRulesRepository(gw.buildService(testSupabase)),
        categoriesRepository: AdminCategoriesRepository(_FakeCategoriesService(testSupabase)),
      );
      addTearDown(vm.dispose);

      // Falla de red en el primer intento -> conserva p_clave para reintento seguro.
      gw.nextWriteError = const PostgrestException(message: 'timeout');
      final firstErr = await vm.savePeriod(
        effectiveFrom: DateTime(2026, 12, 20),
        directSaleDays: 6,
        alternativeChannelsDays: 3,
        categoryId: 2,
      );
      expect(firstErr, contains('Conservamos'));
      final key1 = gw.calls.last.$2['p_clave'];

      gw.nextWriteError = null;
      final ok = await vm.savePeriod(
        effectiveFrom: DateTime(2026, 12, 20),
        directSaleDays: 6,
        alternativeChannelsDays: 3,
        categoryId: 2,
      );
      expect(ok, isNull);
      final key2 = gw.calls
          .where((c) => c.$1 == 'agro_admin_configurar_periodos')
          .last
          .$2['p_clave'];
      expect(key2, key1);

      // Conflicto de versión 40001.
      gw.nextWriteError = const PostgrestException(
        message: 'concurrent update',
        code: '40001',
      );
      final conflict = await vm.savePeriod(
        effectiveFrom: DateTime(2026, 12, 20),
        directSaleDays: 8,
        alternativeChannelsDays: 2,
        categoryId: 2,
        expectedRuleId: 999,
      );
      expect(conflict, contains('Actualiza antes de guardar'));

      // Degradación cuando backend FASE-02.2 todavía no existe (PGRST202).
      gw.nextListError = const PostgrestException(
        message: 'Function missing',
        code: 'PGRST202',
      );
      await vm.loadCategoriesOverview();
      expect(vm.unavailable, isTrue);
      expect(vm.errorMessage, contains('no están disponibles'));
    });

    test('bloquea operaciones cuando no es administrador o está en modo productor', () async {
      final gw = _MemoryRulesGateway();
      final testSupabase = _TestSupabase(Supabase.instance.client);
      bool producerMode = true;
      final vm = AdminCommercialRulesViewModel(
        AdminCommercialRulesRepository(
          gw.buildService(testSupabase, canAccessAdmin: () => !producerMode),
        ),
        categoriesRepository: AdminCategoriesRepository(_FakeCategoriesService(testSupabase)),
        canManageAdmin: () => !producerMode,
      );
      addTearDown(vm.dispose);

      await vm.loadCategoriesOverview();
      expect(vm.denied, isTrue);
      expect(gw.calls, isEmpty);

      final writeDenied = await vm.savePeriod(
        effectiveFrom: DateTime(2026, 12, 20),
        directSaleDays: 5,
        alternativeChannelsDays: 2,
        categoryId: 1,
      );
      expect(writeDenied, contains('Acceso restringido'));
      expect(gw.calls, isEmpty);
    });
  });

  group('FASE-03.2 · Widgets administrativos, flujo CRUD y seguridad por rol/flag', () {
    testWidgets('feature flag desactivado oculta pestaña Reglas, acceso en categorías y sección en detalle sin RPC', (tester) async {
      final gw = _MemoryRulesGateway();
      final testSupabase = _TestSupabase(Supabase.instance.client);
      final auth = _TestAuth(testSupabase);
      final catsVm = AdminCategoriesViewModel(
        AdminCategoriesRepository(_FakeCategoriesService(testSupabase)),
      );
      final rulesVm = AdminCommercialRulesViewModel(
        AdminCommercialRulesRepository(gw.buildService(testSupabase)),
        categoriesRepository: AdminCategoriesRepository(_FakeCategoriesService(testSupabase)),
      );
      addTearDown(() {
        catsVm.dispose();
        rulesVm.dispose();
        auth.dispose();
      });

      expect(assistedPhasesEnabled, isFalse);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthViewModel>.value(
          value: auth,
          child: MaterialApp(
            home: Scaffold(
              body: AdminCatalogView(
                categoriesViewModel: catsVm,
                rulesViewModel: rulesVm,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Categorías'), findsOneWidget);
      expect(find.text('Referencias'), findsOneWidget);
      expect(find.text('Reglas'), findsNothing);
      expect(find.byIcon(Icons.tune_outlined), findsNothing);
      expect(gw.calls, isEmpty);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthViewModel>.value(
          value: auth,
          child: MaterialApp(
            home: AdminProductDetailView(
              product: AdminProduct.fromMap(const {
                'id': 'prod-1',
                'nombre': 'Tomate',
                'productor': 'Demo',
                'categoria': 'Hortalizas',
                'fase': 'Venta directa',
                'fotos': [],
                'recomendaciones': [],
              }),
              categoryId: 1,
              rulesViewModel: rulesVm,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Regla comercial efectiva'), findsNothing);
      expect(gw.calls, isEmpty);
    });

    testWidgets('calendario administrativo mantiene contraste y cierre sin otro encabezado', (tester) async {
      final gw = _MemoryRulesGateway();
      final testSupabase = _TestSupabase(Supabase.instance.client);
      final model = AdminCommercialRulesViewModel(
        AdminCommercialRulesRepository(gw.buildService(testSupabase)));
      addTearDown(model.dispose);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme,
        home: Scaffold(body: Builder(builder: (context) => TextButton(
          onPressed: () => showAdminScopeRulesDialog(context,
            scope: const AdminRuleScope.category(id: 2, label: 'Tubérculos'),
            viewModel: model, enabled: true), child: const Text('Abrir calendario'))))));
      await tester.tap(find.text('Abrir calendario'));
      await tester.pumpAndSettle();
      final bar = find.byType(AppBar);
      expect(bar, findsOneWidget);
      final surface = tester.widget<Material>(find.descendant(of: bar,
        matching: find.byType(Material)).first).color!;
      for (final text in tester.widgetList<RichText>(find.descendant(of: bar,
        matching: find.byType(RichText)))) {
        final color = text.text.style?.color;
        if (color == null) {
          continue;
        }
        final a = color.computeLuminance(), b = surface.computeLuminance();
        expect(((a > b ? a : b) + .05) / ((a > b ? b : a) + .05), greaterThanOrEqualTo(4.5));
      }
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Abrir calendario'), findsOneWidget);
    });

    testWidgets('lista categorías, sugiere 15/7 para nuevas reglas, edita y retira versiones sin uso', (tester) async {
      final gw = _MemoryRulesGateway();
      final testSupabase = _TestSupabase(Supabase.instance.client);
      final auth = _TestAuth(testSupabase);
      final rulesVm = AdminCommercialRulesViewModel(
        AdminCommercialRulesRepository(gw.buildService(testSupabase)),
        categoriesRepository: AdminCategoriesRepository(_FakeCategoriesService(testSupabase)),
        productsRepository: AdminProductsRepository(_FakeProductsService(testSupabase)),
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
              body: AdminCommercialRulesView(
                viewModel: rulesVm,
                enabled: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Identifica categorías configuradas y sin configuración, prioridad y distinción vs caducidad.
      expect(find.textContaining('Producto específico'), findsOneWidget);
      expect(find.textContaining('caducidad'), findsOneWidget);
      expect(find.text('Sin configuración: 1'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Hortalizas'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Hortalizas'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Tubérculos'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Tubérculos'), findsOneWidget);

      // Filtrar solo "Sin configuración" muestra Tubérculos.
      await tester.scrollUntilVisible(
        find.widgetWithText(FilterChip, 'Sin configuración'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.widgetWithText(FilterChip, 'Sin configuración'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Tubérculos'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Tubérculos'), findsOneWidget);
      expect(find.text('Hortalizas'), findsNothing);

      // Abrir calendario de Tubérculos y crear regla nueva sin valores prellenados.
      await tester.ensureVisible(find.text('Configurar regla'));
      await tester.tap(find.text('Configurar regla'));
      await tester.pumpAndSettle();
      expect(find.text('Sin configuración para esta categoría.'), findsOneWidget);

      await tester.ensureVisible(find.text('Nueva versión de periodos'));
      await tester.tap(find.text('Nueva versión de periodos'));
      await tester.pumpAndSettle();

      final directField = tester.widget<TextFormField>(
        find.byKey(const ValueKey('rule-direct-days')),
      );
      final altField = tester.widget<TextFormField>(
        find.byKey(const ValueKey('rule-alternative-days')),
      );
      expect(directField.controller!.text, '15');
      expect(altField.controller!.text, '7');

      // Seleccionar fecha hoy vía DatePicker y completar periodos 0 + 0 (rechazado) y luego 4 + 2.
      await tester.tap(find.byKey(const ValueKey('rule-date-picker-button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(DatePickerDialog),
              matching: find.byType(TextButton),
            )
            .last,
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('rule-direct-days')), '0');
      await tester.enterText(find.byKey(const ValueKey('rule-alternative-days')), '0');
      await tester.tap(find.text('Guardar regla'));
      await tester.pumpAndSettle();
      expect(find.textContaining('al menos 1 día'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('rule-direct-days')), '4');
      await tester.enterText(find.byKey(const ValueKey('rule-alternative-days')), '2');
      await tester.tap(find.text('Guardar regla'));
      await tester.pumpAndSettle();

      // Diálogo de confirmación muestra resumen e impacto real.
      expect(find.text('Confirmar regla comercial'), findsOneWidget);
      await tester.tap(find.text('Confirmar y guardar'));
      await tester.pumpAndSettle();

      expect(find.text('Venta directa: 4 días'), findsOneWidget);
      expect(find.text('Canales alternativos: 2 días'), findsOneWidget);

      // Editar versión creada -> sustituye con p_regla_esperada.
      await tester.drag(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, -180),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('rule-direct-days')), '6');
      await tester.tap(find.text('Guardar regla'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar y guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Venta directa: 6 días'), findsOneWidget);

      // Permitir que se oculte el SnackBar antes de pulsar Retirar debajo.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Retirar versión -> envía p_retirar: true tras confirmar.
      await tester.drag(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, -180),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retirar').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar retiro'));
      await tester.pumpAndSettle();
      expect(find.text('Sin configuración para esta categoría.'), findsOneWidget);
    });

    testWidgets('detalle de producto muestra prioridad Categoría vs Producto y gestión de excepción', (tester) async {
      final gw = _MemoryRulesGateway();
      final testSupabase = _TestSupabase(Supabase.instance.client);
      final auth = _TestAuth(testSupabase);
      final rulesVm = AdminCommercialRulesViewModel(
        AdminCommercialRulesRepository(gw.buildService(testSupabase)),
        categoriesRepository: AdminCategoriesRepository(_FakeCategoriesService(testSupabase)),
      );
      addTearDown(() {
        rulesVm.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthViewModel>.value(
          value: auth,
          child: MaterialApp(
            home: AdminProductDetailView(
              product: AdminProduct.fromMap(const {
                'id': 'prod-1',
                'nombre': 'Tomate orgánico',
                'productor': 'Productor Demo',
                'id_categoria': 1,
                'categoria': 'Hortalizas',
                'fase': 'Venta directa',
                'fotos': [],
                'recomendaciones': [],
              }),
              categoryId: 1,
              rulesViewModel: rulesVm,
              rulesEnabled: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Regla comercial efectiva'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Origen efectivo: Categoría'), findsOneWidget);
      expect(find.textContaining('Venta directa: 5 días'), findsOneWidget);
      expect(find.textContaining('8 días desde cosecha real'), findsOneWidget);

      // Agrega excepción de producto (3 d / 2 d) -> prioridad cambia a Producto específico.
      await tester.ensureVisible(find.text('Gestionar excepciones del producto'));
      await tester.tap(find.text('Gestionar excepciones del producto'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Nueva excepción de producto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nueva excepción de producto'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rule-date-picker-button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(DatePickerDialog),
              matching: find.byType(TextButton),
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('rule-direct-days')), '3');
      await tester.enterText(find.byKey(const ValueKey('rule-alternative-days')), '2');
      await tester.tap(find.text('Guardar regla'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar y guardar'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Aplica: Producto específico'),
        -150,
        scrollable: find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Aplica: Producto específico'), findsOneWidget);
      expect(find.textContaining('Regla de categoría heredable'), findsOneWidget);

      // Cerrar diálogo y comprobar que AdminProductDetailView refleja la nueva prioridad.
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('Origen efectivo: Producto específico'), findsOneWidget);
      expect(find.textContaining('Venta directa: 3 días'), findsOneWidget);
    });

    testWidgets('impide acceso a reglas en modo productor tanto en UI como en AppRouter', (tester) async {
      final gw = _MemoryRulesGateway();
      final testSupabase = _TestSupabase(Supabase.instance.client);
      final auth = _TestAuth(testSupabase, producerMode: true);
      final rulesVm = AdminCommercialRulesViewModel(
        AdminCommercialRulesRepository(
          gw.buildService(testSupabase, canAccessAdmin: () => !auth.isAdminProducerMode),
        ),
        categoriesRepository: AdminCategoriesRepository(_FakeCategoriesService(testSupabase)),
        canManageAdmin: () => !auth.isAdminProducerMode,
      );
      addTearDown(() {
        rulesVm.dispose();
        auth.dispose();
      });

      expect(
        AppRouter.roleRedirect(
          UserRole.admin,
          Uri.parse(AppRoutes.adminCategories),
          mode: AdminNavigationMode.producer,
        ),
        AppRoutes.home,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthViewModel>.value(
          value: auth,
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: AdminCommercialRulesView(
                      viewModel: rulesVm,
                      enabled: true,
                    ),
                  ),
                  Expanded(
                    child: AdminCategoriesView(
                      viewModel: AdminCategoriesViewModel(
                        AdminCategoriesRepository(
                          _FakeCategoriesService(testSupabase),
                        ),
                      ),
                      rulesViewModel: rulesVm,
                      rulesEnabled: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Acceso restringido'), findsOneWidget);
      expect(find.byIcon(Icons.tune_outlined), findsNothing);
      expect(gw.calls, isEmpty);

      // Productor regular (sin rol administrativo) también queda bloqueado en cliente.
      final nonAdminAuth = _TestAuth(
        testSupabase,
        role: UserRole.producer,
        verifiedAdmin: false,
      );
      addTearDown(nonAdminAuth.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthViewModel>.value(
          value: nonAdminAuth,
          child: MaterialApp(
            home: Scaffold(
              body: AdminCommercialRulesView(
                viewModel: AdminCommercialRulesViewModel(
                  AdminCommercialRulesRepository(
                    gw.buildService(testSupabase, canAccessAdmin: () => false),
                  ),
                ),
                enabled: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Acceso restringido'), findsOneWidget);
      expect(gw.calls, isEmpty);
    });
  });
}
