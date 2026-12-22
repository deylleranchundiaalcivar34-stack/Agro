import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/marketplace_revision.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/router/app_router.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/phase_proposal.dart';
import 'package:proyecto_agro/features/products/data/models/preorder_policy.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/phase_repository.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/data/services/phase_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/phase_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_detail_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/products_catalog_view.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/phase_proposal_panel.dart';
import 'package:proyecto_agro/features/profile/data/models/profile_notification.dart';
import 'package:proyecto_agro/features/profile/data/repositories/profile_notifications_repository.dart';
import 'package:proyecto_agro/features/profile/presentation/viewmodels/profile_notifications_viewmodel.dart';
import 'package:proyecto_agro/features/profile/presentation/views/profile_notifications_view.dart';

class _TestSupabase extends SupabaseService {
  _TestSupabase(this._client);
  final SupabaseClient _client;
  String? userId = 'owner-1';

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

class _TestAuthViewModel extends AuthViewModel {
  _TestAuthViewModel(SupabaseService supabase)
      : super(
          supabaseService: supabase,
          profileRepository: ProfileRepository(supabaseService: supabase),
        );

  UserRole role = UserRole.producer;
  String? uid = 'owner-1';
  bool authenticated = true;
  bool verifiedAdmin = false;
  bool adminProducer = false;

  @override
  UserRole get selectedRole => role;

  @override
  bool get isAuthenticated => authenticated;

  @override
  bool get isVerifiedAdministrator => verifiedAdmin;

  @override
  bool get isAdminProducerMode => adminProducer;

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

class _FakeProductsViewModel extends ProductsViewModel {
  _FakeProductsViewModel(ProductsRepository repo) : super(productsRepository: repo);

  final Map<String, AgriculturalProduct> store = {};
  int myPublicationsLoads = 0;

  @override
  ProductsStatus get myStatus => ProductsStatus.ready;

  @override
  List<AgriculturalProduct> get myProducts => store.values.toList();

  @override
  List<AgriculturalProduct> get products => const [];

  @override
  ProductsStatus get catalogueStatus => ProductsStatus.ready;

  @override
  Future<void> loadMyPublications({bool force = false}) async {
    myPublicationsLoads++;
    notifyListeners();
  }

  @override
  Future<void> loadCatalogue({bool force = false, Duration? timeout}) async {}

  @override
  Future<void> loadCategories({bool force = false}) async {}

  @override
  Future<AgriculturalProduct?> getProduct(String id) async => store[id];

  @override
  Future<void> refreshInventoryProducts() async {}
}

class _FakeInboxRepository extends ProfileNotificationsRepository {
  _FakeInboxRepository() : super(supabaseService: SupabaseService());
  final _stream = StreamController<List<ProfileNotification>>.broadcast();

  @override
  Stream<List<ProfileNotification>> watchMine(String userId) => _stream.stream;

  void emit(List<ProfileNotification> items) => _stream.add(items);

  Future<void> close() => _stream.close();
}

class _SimulatedPhaseRepository extends PhaseRepository {
  _SimulatedPhaseRepository() : super(PhaseService(SupabaseService()));

  final List<String> calls = [];
  final List<PhaseJson> submissions = [];
  Completer<void>? pendingSubmit;
  Object? nextDetailError;
  Object? nextSubmitError;

  bool preorderPolicyUnavailable = false;

  @override
  Future<PreorderPolicy> preorderPolicy(String account) async {
    if (preorderPolicyUnavailable) {
      throw const PostgrestException(
        message: 'RPC pendiente',
        code: 'PGRST202',
      );
    }
    return const PreorderPolicy(maxDays: 5);
  }

  Map<String, String> pendingByProduct = {'prod-1': 'prop-1'};
  int unreadCount = 1;
  bool readFlag = false;
  bool currentPublished = true;

  PhaseJson proposalData = {
    'id_propuesta': 'prop-1',
    'id_producto': 'prod-1',
    'id_productor': 'owner-1',
    'id_fase_origen': 2,
    'fase_origen': 'preventa',
    'id_fase_destino': 1,
    'fase_destino': 'venta directa',
    'motivo': 'confirmar_cosecha_estimada',
    'estado': 'pendiente',
    'vigente': true,
    'actualizada_en': '2026-12-17T10:00:00Z',
    'evaluacion_actual': {
      'id_producto': 'prod-1',
      'id_productor': 'owner-1',
      'es_candidato': true,
      'motivo': 'confirmar_cosecha_estimada',
      'bloqueos': <String>[],
      'unidad_medida': 'unidad',
      'stock_disponible': null,
      'cantidad_estimada': 10,
      'fecha_real_cosecha': null,
      'id_historial': 'hist-1',
      'id_movimiento': null,
      'id_regla': null,
    },
    'requiere_datos': {
      'requiere_confirmacion': true,
      'campos': ['cantidad', 'unidad', 'precio', 'confirmado', 'fecha_real_cosecha'],
    },
  };

  @override
  Future<PhaseInbox> inbox(String account) async {
    calls.add('inbox:$account');
    return (
      pending: Map<String, String>.from(pendingByProduct),
      alerts: [
        ProfileNotification(
          id: 'notif-1',
          title: 'Propuesta: pasar a Venta directa',
          message: 'Tu lote "Tomates" cumple las condiciones.',
          isRead: readFlag,
          createdAt: DateTime.utc(2026, 12, 17, 15),
          referenceType: 'propuesta_fase',
          referenceId: 'prop-1',
        ),
      ],
      unread: unreadCount,
    );
  }

  @override
  Future<PhaseTarget> resolve(String account, String reference) async {
    calls.add('resolve:$reference');
    if (account != 'owner-1' || (reference != 'notif-1' && reference != 'prop-1')) {
      throw const PostgrestException(message: 'No autorizado', code: '42501');
    }
    return const PhaseTarget('prod-1', 'prop-1', 'notif-1');
  }

  @override
  Future<int> mark(String account, String id) async {
    calls.add('mark:$id');
    readFlag = true;
    unreadCount = 0;
    return 0;
  }

  @override
  Future<PhaseProposal> detail(String account, String proposal) async {
    calls.add('detail:$proposal');
    if (nextDetailError != null) throw nextDetailError!;
    return PhaseProposal(Map<String, dynamic>.from(proposalData));
  }

  @override
  Future<PhaseJson> submit(
    String account,
    PhaseAction action,
    PhaseJson arguments,
  ) async {
    calls.add('submit:${action.verb}');
    submissions.add({'action': action.verb, ...arguments});
    if (pendingSubmit != null) await pendingSubmit!.future;
    if (nextSubmitError != null) throw nextSubmitError!;

    if (action == PhaseAction.accept) {
      pendingByProduct.remove(proposalData['id_producto']);
      proposalData = {...proposalData, 'estado': 'aceptada', 'vigente': false};
      return {
        'propuesta': {...proposalData},
        'transicion': {
          'id_producto': 'prod-1',
          'id_productor': 'owner-1',
          'id_fase_actual': proposalData['id_fase_destino'],
          'fase_anterior': proposalData['id_fase_origen'],
          'historial_registrado': true,
          'estado_publicacion': proposalData['fase_destino'] == 'aprovechamiento orgánico'
              ? false
              : currentPublished,
          'unidad_medida': 'unidad',
          'cantidad_disponible': arguments['p_cantidad'] ?? 10,
          'precio_unitario': arguments['p_precio'],
        },
      };
    }

    pendingByProduct.remove(proposalData['id_producto']);
    proposalData = {
      ...proposalData,
      'estado': action.state,
      'vigente': false,
      if (arguments['p_proxima_fecha'] != null)
        'proxima_evaluacion_en': arguments['p_proxima_fecha'],
    };
    return {...proposalData};
  }
}

AgriculturalProduct _product({
  String id = 'prod-1',
  String producerId = 'owner-1',
  int phaseId = 2,
  String phaseName = 'Preventa',
  double quantity = 10,
  double price = 4.5,
  ProductUnit unit = ProductUnit.unidad,
  bool isPublished = true,
}) => AgriculturalProduct(
  id: id,
  producerId: producerId,
  categoryId: 1,
  phaseId: phaseId,
  name: 'Tomates F031',
  availableQuantity: quantity,
  unitPrice: price,
  unit: unit,
  isPublished: isPublished,
  categoryName: 'Hortalizas',
  phaseName: phaseName,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        // ignore: deprecated_member_use
        anonKey: 'fake-anon-key',
        httpClient: MockClient((r) async {
          if (r.url.path.contains('/ubicaciones_productores_publicas') ||
              r.url.path.contains('/usuarios')) {
            return http.Response('[]', 200, request: r);
          }
          return http.Response('{}', 200, request: r);
        }),
      );
    } catch (_) {
      // Ya inicializado por otro archivo de pruebas si se ejecuta en conjunto.
    }
  });

  group('FASE-03.1 · Feature flag, modelos y contratos HTTP/RPC', () {
    test('feature flag está desactivado por defecto', () {
      expect(assistedPhasesEnabled, isFalse);
      expect(
        PhaseTarget.path('prod-1', 'prop-1'),
        '/products/prod-1?propuesta=prop-1',
      );
    });

    test('PhaseProposal.matches admite lote oculto y valida saldo, unidad y bloqueos', () {
      final base = {
        'id_propuesta': 'prop-1',
        'id_producto': 'prod-1',
        'id_productor': 'owner-1',
        'id_fase_origen': 2,
        'fase_origen': 'preventa',
        'id_fase_destino': 1,
        'fase_destino': 'venta directa',
        'estado': 'pendiente',
        'vigente': true,
        'evaluacion_actual': {
          'id_producto': 'prod-1',
          'id_productor': 'owner-1',
          'es_candidato': true,
          'bloqueos': <String>[],
          'unidad_medida': 'unidad',
        },
        'requiere_datos': {
          'campos': ['cantidad', 'unidad', 'precio', 'confirmado'],
        },
      };

      final hiddenPresale = _product(isPublished: false);
      expect(PhaseProposal(base).matches(hiddenPresale), isTrue);

      final directSale = _product(
        phaseId: 1,
        phaseName: 'Venta directa',
        quantity: 12,
      );
      final vdProposal = PhaseProposal({
        ...base,
        'id_fase_origen': 1,
        'fase_origen': 'venta directa',
        'id_fase_destino': 3,
        'fase_destino': 'canales alternativos',
        'evaluacion_actual': {
          'id_producto': 'prod-1',
          'id_productor': 'owner-1',
          'es_candidato': true,
          'bloqueos': <String>[],
          'unidad_medida': 'unidad',
          'stock_disponible': 12,
          'fecha_real_cosecha': '2026-12-10',
        },
      });
      expect(vdProposal.matches(directSale), isTrue);
      expect(vdProposal.matches(_product(phaseId: 1, phaseName: 'Venta directa', quantity: 9)), isFalse);
      expect(vdProposal.matches(_product(producerId: 'otro', phaseId: 1, phaseName: 'Venta directa', quantity: 12)), isFalse);

      expect(PhaseProposal.blockerLabel('reserva_abierta'), contains('reservado'));
      expect(
        PhaseProposal({...base, 'motivo_invalidacion': 'cambio_manual_de_fase'}).obsoleteReason,
        contains('cambió de fase'),
      );
    });

    test('PhaseRepository llama las 4 RPC de FASE-02.5 y pagina notificaciones por cursor', () async {
      final rpcCalls = <String, List<Map<String, dynamic>>>{};
      final client = SupabaseClient(
        'https://example.supabase.co',
        'fake',
        httpClient: MockClient((r) async {
          final name = r.url.path.split('/').last;
          final body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
          rpcCalls.putIfAbsent(name, () => []).add(body);
          if (name == 'agro_contar_notificaciones_fase') {
            return http.Response(jsonEncode({'no_leidas': 2}), 200, request: r);
          }
          if (name == 'agro_listar_mis_propuestas_fase') {
            return http.Response(
              jsonEncode([
                {'id_producto': 'prod-1', 'id_propuesta': 'prop-1', 'id_productor': 'owner-1', 'estado': 'pendiente'},
              ]),
              200,
              request: r,
            );
          }
          if (name == 'agro_listar_notificaciones_fase') {
            if (!body.containsKey('p_despues')) {
              final page1 = List.generate(
                100,
                (i) => {
                  'id_notificacion': 'n-${i.toString().padLeft(3, '0')}',
                  'id_propuesta': 'prop-$i',
                  'id_producto': 'prod-$i',
                  'titulo': 'Propuesta $i',
                  'mensaje_cuerpo': 'Detalle $i',
                  'estado_aviso': 'activo',
                  'estado_propuesta': 'pendiente',
                  'leida': i > 1,
                  'creado_en': DateTime.utc(2026, 12, 17, 10, 0, i).toIso8601String(),
                },
              );
              return http.Response(jsonEncode(page1), 200, request: r);
            }
            return http.Response(
              jsonEncode([
                {
                  'id_notificacion': 'n-100',
                  'id_propuesta': 'prop-100',
                  'id_producto': 'prod-100',
                  'titulo': 'Propuesta 100',
                  'mensaje_cuerpo': 'Detalle 100',
                  'estado_aviso': 'activo',
                  'estado_propuesta': 'pendiente',
                  'leida': true,
                  'creado_en': '2026-12-16T08:00:00Z',
                },
              ]),
              200,
              request: r,
            );
          }
          if (name == 'agro_resolver_notificacion_fase') {
            return http.Response(
              jsonEncode({
                'autorizado': true,
                'tipo': 'propuesta_fase',
                'id_notificacion': 'n-000',
                'id_propuesta': 'prop-0',
                'id_producto': 'prod-0',
                'ruta_flutter': '/products/prod-0?propuesta=prop-0',
              }),
              200,
              request: r,
            );
          }
          if (name == 'agro_marcar_notificaciones_fase_leidas') {
            return http.Response(jsonEncode({'marcadas': 1, 'no_leidas_restantes': 1}), 200, request: r);
          }
          return http.Response('{}', 200, request: r);
        }),
      );
      final repo = PhaseRepository(PhaseService(_TestSupabase(client)));
      final inbox = await repo.inbox('owner-1');
      expect(inbox.unread, 2);
      expect(inbox.alerts.length, 101);
      expect(rpcCalls['agro_listar_notificaciones_fase']!.length, 2);
      expect(
        rpcCalls['agro_listar_notificaciones_fase']![1]['p_despues_id'],
        'n-000',
      );

      final target = await repo.resolve('owner-1', 'n-000');
      expect(target.location, '/products/prod-0?propuesta=prop-0');

      final remaining = await repo.mark('owner-1', 'n-000');
      expect(remaining, 1);
      expect(rpcCalls['agro_marcar_notificaciones_fase_leidas']!.single['p_ids'], ['n-000']);
    });

    test('degrada sin errores cuando RPC aún no existen en remoto (PGRST202)', () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'fake',
        httpClient: MockClient(
          (r) async => http.Response(
            jsonEncode({'code': 'PGRST202', 'message': 'Could not find the function'}),
            404,
            request: r,
          ),
        ),
      );
      final vm = PhaseViewModel(PhaseRepository(PhaseService(_TestSupabase(client))));
      addTearDown(vm.dispose);
      vm.setAccount('owner-1');
      await Future<void>.delayed(Duration.zero);
      await vm.refresh();
      expect(vm.unavailable, isTrue);
      expect(vm.error, isNull);
      expect(vm.pending, isEmpty);
      expect(vm.unread, 0);
    });

    test('evita doble pulsación, reutiliza p_clave al reintentar e invalida MarketplaceRevision al aceptar', () async {
      final repo = _SimulatedPhaseRepository();
      final vm = PhaseViewModel(repo);
      addTearDown(vm.dispose);
      vm.setAccount('owner-1');
      await Future<void>.delayed(Duration.zero);

      final prod = _product(isPublished: false);
      final proposal = PhaseProposal(repo.proposalData);

      // Concurrente mientras la primera escritura espera -> rechaza doble pulsación.
      repo.pendingSubmit = Completer<void>();
      final first = vm.decide(proposal, prod, PhaseAction.accept, {
        'p_cantidad': 10,
        'p_precio': 4.5,
        'p_unidad': 'unidad',
        'p_confirmado': true,
        'p_fecha_real': '2026-12-16',
      });
      await Future<void>.delayed(Duration.zero);
      await expectLater(
        vm.decide(proposal, prod, PhaseAction.accept, {'p_confirmado': true}),
        throwsStateError,
      );

      // Simular fallo de red en primer intento -> mantiene misma clave de idempotencia.
      repo.nextSubmitError = const PostgrestException(message: 'timeout');
      repo.pendingSubmit!.complete();
      repo.pendingSubmit = null;
      await expectLater(first, throwsA(isA<PostgrestException>()));
      final firstKey = repo.submissions.single['p_clave'];

      // Reintento limpio con producto oculto conservado -> éxito y misma p_clave.
      repo.nextSubmitError = null;
      repo.currentPublished = false;
      final beforeRev = MarketplaceRevision.value;
      final updated = await vm.decide(proposal, prod, PhaseAction.accept, {
        'p_cantidad': 10,
        'p_precio': 4.5,
        'p_unidad': 'unidad',
        'p_confirmado': true,
        'p_fecha_real': '2026-12-16',
      });
      expect(updated, isNotNull);
      expect(updated!.phaseName, 'Venta directa');
      expect(updated.isPublished, isFalse);
      expect(repo.submissions[1]['p_clave'], firstKey);
      expect(MarketplaceRevision.value, greaterThan(beforeRev));
    });
  });

  group('FASE-03.1 · Navegación desde notificaciones, Mis publicaciones y Detalle', () {
    testWidgets('marcar todas usa el contrato privado de fases y aísla cuentas', (tester) async {
      final repo = _SimulatedPhaseRepository();
      final phases = PhaseViewModel(repo)..setAccount('owner-1');
      final publicRepo = _FakeInboxRepository();
      final inbox = ProfileNotificationsViewModel(publicRepo, phases: phases)
        ..setAccount('owner-1');
      addTearDown(() async {
        inbox.dispose();
        phases.dispose();
        await publicRepo.close();
      });
      publicRepo.emit(const []);
      await tester.pump();
      expect(inbox.unreadCount, 1);
      await inbox.markAllAsRead();
      expect(repo.calls.where((c) => c == 'mark:notif-1').length, 1);
      expect(inbox.unreadCount, 0);
      inbox.setAccount('buyer-2');
      publicRepo.emit(const []);
      await tester.pump();
      expect(inbox.notifications, isEmpty);
      expect(await phases.markAlertRead('inexistente'), isFalse);
    });

    testWidgets('abrir notificación navega al detalle y solo marca lectura cuando el panel es visible', (tester) async {
      final repo = _SimulatedPhaseRepository();
      final phaseVm = PhaseViewModel(repo);
      final inboxRepo = _FakeInboxRepository();
      final notifVm = ProfileNotificationsViewModel(inboxRepo, phases: phaseVm);
      final testSupabase = _TestSupabase(Supabase.instance.client);
      final authVm = _TestAuthViewModel(testSupabase);
      final productsRepo = ProductsRepository(supabaseService: testSupabase);
      final productsVm = _FakeProductsViewModel(productsRepo);
      productsVm.store['prod-1'] = _product();

      phaseVm.setAccount('owner-1');
      notifVm.setAccount('owner-1');
      await tester.pump();

      final router = GoRouter(
        initialLocation: AppRoutes.profileNotifications,
        routes: [
          GoRoute(
            path: AppRoutes.profileNotifications,
            builder: (_, _) => const ProfileNotificationsView(),
          ),
          GoRoute(
            path: AppRoutes.productDetail,
            builder: (_, state) => ProductDetailView(
              productId: state.pathParameters['id']!,
              proposalId: state.uri.queryParameters['propuesta'],
              phaseTarget: state.extra is PhaseTarget
                  ? state.extra as PhaseTarget
                  : null,
              producerLocation: Future.value(null),
              producerAvatar: Future.value(null),
            ),
          ),
        ],
      );
      addTearDown(() async {
        router.dispose();
        await inboxRepo.close();
        notifVm.dispose();
        phaseVm.dispose();
        productsVm.dispose();
        authVm.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
            ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ChangeNotifierProvider<ProfileNotificationsViewModel>.value(value: notifVm),
            ChangeNotifierProvider<ProductsViewModel>.value(value: productsVm),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      inboxRepo.emit(const []);
      await tester.pumpAndSettle();

      // El espejo público en alertas_notificaciones queda deduplicado (1 sola fila, 1 sin leer).
      inboxRepo.emit([
        ProfileNotification(
          id: 'mirror-1',
          title: 'Espejo público',
          message: 'Ignorado',
          isRead: false,
          referenceType: 'propuesta_fase',
          referenceId: 'prop-1',
        ),
      ]);
      await tester.pumpAndSettle();
      expect(notifVm.unreadCount, 1);
      expect(find.text('Propuesta: pasar a Venta directa'), findsOneWidget);
      expect(find.text('Espejo público'), findsNothing);
      expect(repo.calls.where((c) => c.startsWith('mark:')), isEmpty);

      // Tocar la notificación resuelve ruta y navega al detalle sin marcar lectura mientras no esté en primer plano.
      addTearDown(() {
        Supabase.instance.client.auth.stopAutoRefresh();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.tap(find.text('Propuesta: pasar a Venta directa'));
      await tester.pumpAndSettle();

      expect(repo.calls, contains('resolve:prop-1'));
      expect(find.text('Propuesta de fase'), findsOneWidget);
      expect(find.text('Preventa → Venta directa'), findsOneWidget);
      expect(find.text('Confirmar cosecha y revisar'), findsOneWidget);
      expect(repo.calls.where((c) => c.startsWith('mark:')), isEmpty);

      // Al volver al primer plano con el panel visible, registra la lectura persistente una sola vez.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(repo.calls.where((c) => c == 'mark:notif-1').length, 1);
      expect(notifVm.unreadCount, 0);
      Supabase.instance.client.auth.stopAutoRefresh();
    });

    testWidgets('Mis publicaciones muestra contador de atención, acceso directo y actualiza al volver', (tester) async {
      final repo = _SimulatedPhaseRepository();
      final phaseVm = PhaseViewModel(repo);
      final testSupabase = _TestSupabase(Supabase.instance.client);
      final authVm = _TestAuthViewModel(testSupabase);
      final productsVm = _FakeProductsViewModel(
        ProductsRepository(supabaseService: testSupabase),
      );
      productsVm.store['prod-1'] = _product();
      phaseVm.setAccount('owner-1');
      await tester.pump();

      final router = GoRouter(
        initialLocation: '${AppRoutes.products}?mine=true',
        routes: [
          GoRoute(
            path: AppRoutes.products,
            builder: (_, state) => ProductsCatalogView(
              initialMine: state.uri.queryParameters['mine'] == 'true',
            ),
            routes: [
              GoRoute(
                path: ':id',
                builder: (_, state) => ProductDetailView(
                  productId: state.pathParameters['id']!,
                  proposalId: state.uri.queryParameters['propuesta'],
                  phaseTarget: state.extra is PhaseTarget
                      ? state.extra as PhaseTarget
                      : null,
                  producerLocation: Future.value(null),
                  producerAvatar: Future.value(null),
                ),
              ),
            ],
          ),
        ],
      );
      addTearDown(() {
        router.dispose();
        phaseVm.dispose();
        productsVm.dispose();
        authVm.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
            ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ChangeNotifierProvider<ProductsViewModel>.value(value: productsVm),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Requieren atención: 1'), findsOneWidget);
      expect(find.text('Revisar propuesta'), findsOneWidget);

      await tester.ensureVisible(find.text('Revisar propuesta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revisar propuesta'));
      await tester.pumpAndSettle();
      expect(find.text('Propuesta de fase'), findsOneWidget);

      // Rechazar propuesta desde el panel y verificar confirmación persistente en pantalla.
      await tester.tap(find.text('Rechazar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rechazar propuesta'));
      await tester.pumpAndSettle();
      expect(find.text('Propuesta rechazada'), findsOneWidget);
    });

    testWidgets('muestra restricciones, estado obsoleto y permite aceptar Preventa con cosecha y formulario existente', (tester) async {
      final repo = _SimulatedPhaseRepository();
      final phaseVm = PhaseViewModel(repo);
      final testSupabase = _TestSupabase(Supabase.instance.client);
      final authVm = _TestAuthViewModel(testSupabase);
      final productsVm = _FakeProductsViewModel(
        ProductsRepository(supabaseService: testSupabase),
      );
      var currentProduct = _product();
      phaseVm.setAccount('owner-1');
      await tester.pump();

      // Caso 1: Propuesta obsoleta con bloqueos muestra motivo y botón Actualizar producto.
      repo.proposalData = {
        ...repo.proposalData,
        'estado': 'obsoleta',
        'vigente': false,
        'motivo_invalidacion': 'cambio_manual_de_fase',
        'evaluacion_actual': {
          ...(repo.proposalData['evaluacion_actual'] as PhaseJson),
          'es_candidato': false,
          'bloqueos': ['pedido_abierto', 'reserva_abierta'],
        },
      };

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
            ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ChangeNotifierProvider<ProductsViewModel>.value(value: productsVm),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PhaseProposalPanel(
                  product: currentProduct,
                  proposalId: 'prop-1',
                  reload: () {},
                  onChanged: (p) => currentProduct = p,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Propuesta obsoleta'), findsOneWidget);
      expect(find.textContaining('cambió de fase manualmente'), findsOneWidget);
      expect(find.textContaining('pedidos abiertos'), findsOneWidget);
      expect(find.textContaining('stock reservado'), findsOneWidget);
      expect(find.text('Actualizar producto'), findsOneWidget);
      expect(find.text('Aceptar propuesta'), findsNothing);

      // Caso 2: Preventa válida sin cosecha confirmada pide fecha real y reutiliza _PhaseTransitionForm.
      repo.proposalData = {
        ...repo.proposalData,
        'estado': 'pendiente',
        'vigente': true,
        'motivo_invalidacion': null,
        'evaluacion_actual': {
          ...(repo.proposalData['evaluacion_actual'] as PhaseJson),
          'es_candidato': true,
          'bloqueos': <String>[],
        },
      };
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
            ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ChangeNotifierProvider<ProductsViewModel>.value(value: productsVm),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: StatefulBuilder(
                  builder: (context, setState) => PhaseProposalPanel(
                    product: currentProduct,
                    proposalId: 'prop-1',
                    reload: () {},
                    onChanged: (p) => setState(() => currentProduct = p),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirmar cosecha y revisar'));
      await tester.pumpAndSettle();
      // Confirmar DatePicker localizado en es_EC con la fecha de hoy.
      await tester.tap(
        find
            .descendant(
              of: find.byType(DatePickerDialog),
              matching: find.byType(TextButton),
            )
            .last,
      );
      await tester.pumpAndSettle();

      // Reutiliza el formulario existente con cantidad y precio.
      await tester.enterText(find.byKey(const ValueKey('direct-sale-quantity')), '10');
      await tester.enterText(find.byKey(const ValueKey('direct-sale-price')), '4.50');
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Revisar cambio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revisar cambio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar cambio'));
      await tester.pumpAndSettle();

      expect(currentProduct.phaseName, 'Venta directa');
      expect(repo.submissions.single['action'], 'aceptar');
      expect(repo.submissions.single['p_confirmado'], isTrue);
      expect(repo.submissions.single['p_fecha_real'], isNotNull);

      // Posponer desde otra propuesta pendiente solicita nueva fecha y confirma en pantalla.
      repo.pendingByProduct['prod-1'] = 'prop-2';
      repo.proposalData = {
        ...repo.proposalData,
        'id_propuesta': 'prop-2',
        'id_fase_origen': 1,
        'fase_origen': 'venta directa',
        'id_fase_destino': 4,
        'fase_destino': 'canales alternativos',
        'motivo': 'periodo_venta_directa_cumplido',
        'estado': 'pendiente',
        'vigente': true,
        'evaluacion_actual': {
          ...(repo.proposalData['evaluacion_actual'] as PhaseJson),
          'es_candidato': true,
          'motivo': 'periodo_venta_directa_cumplido',
          'bloqueos': <String>[],
          'fecha_real_cosecha': '2026-12-10',
          'stock_disponible': 10,
        },
        'requiere_datos': {
          'requiere_confirmacion': false,
          'campos': ['cantidad', 'unidad', 'precio', 'confirmado'],
        },
      };
      var postponeProduct = _product(
        phaseId: 1,
        phaseName: 'Venta directa',
        quantity: 10,
        price: 4.5,
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthViewModel>.value(value: authVm),
            ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
            ChangeNotifierProvider<ProductsViewModel>.value(value: productsVm),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PhaseProposalPanel(
                  key: const ValueKey('panel-postpone'),
                  product: postponeProduct,
                  proposalId: 'prop-2',
                  reload: () {},
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Posponer'));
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

      expect(find.textContaining('Propuesta pospuesta hasta'), findsOneWidget);
      expect(repo.submissions.last['action'], 'posponer');
      expect(repo.submissions.last['p_proxima_fecha'], isNotNull);
    });

    for (final unavailable in [false, true]) {
      testWidgets(
        'reprogramar Preventa respeta plazo y migración disponible: $unavailable',
        (tester) async {
          final repo = _SimulatedPhaseRepository()
            ..preorderPolicyUnavailable = unavailable;
          final vm = PhaseViewModel(repo, proposalsEnabled: true)
            ..setAccount('owner-1');
          addTearDown(vm.dispose);
          var reloads = 0;
          await tester.pumpWidget(
            ChangeNotifierProvider.value(
              value: vm,
              child: MaterialApp(
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: PhaseProposalPanel(
                      product: _product(),
                      proposalId: 'prop-1',
                      reload: () => reloads++,
                      onChanged: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Reprogramar fecha'));
          await tester.pumpAndSettle();
          if (unavailable) {
            expect(find.byType(DatePickerDialog), findsNothing);
            expect(repo.submissions, isEmpty);
            expect(reloads, 0);
          } else {
            final picker = tester.widget<DatePickerDialog>(
              find.byType(DatePickerDialog),
            );
            expect(picker.lastDate.difference(phaseToday()).inDays, 5);
            expect(picker.firstDate, phaseToday().add(const Duration(days: 1)));
            Navigator.of(tester.element(find.byType(DatePickerDialog)))
                .pop(picker.firstDate);
            await tester.pumpAndSettle();
            expect(
              repo.submissions.single['p_proxima_fecha'],
              phaseDate(picker.firstDate),
            );
            expect(repo.submissions.single['action'], 'posponer');
            expect(reloads, 1);
            expect(
              find.textContaining('Disponibilidad reprogramada:'),
              findsOneWidget,
            );
          }
        },
      );
    }

    test('AppRouter configura deep-link /products/:id?propuesta=<id> sin romper redirección de rol', () {
      expect(
        AppRouter.roleRedirect(
          UserRole.buyer,
          Uri.parse('/products/prod-1?propuesta=prop-1'),
        ),
        isNull,
      );
      expect(
        PhaseTarget.path('prod-99', 'prop-88'),
        '/products/prod-99?propuesta=prop-88',
      );
    });
  });
}
