import 'dart:async';
import 'dart:convert';
import 'package:proyecto_agro/features/products/data/models/agricultural_category.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/widgets/agro_loading.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/chat/data/models/contact_request.dart';
import 'package:proyecto_agro/features/chat/data/repositories/contact_requests_repository.dart';
import 'package:proyecto_agro/features/favorites/data/repositories/favorites_repository.dart';
import 'package:proyecto_agro/features/favorites/presentation/viewmodels/favorites_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/models/product_inventory.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/products_catalog_view.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_card.dart';
import 'package:proyecto_agro/features/profile/data/repositories/profile_orders_repository.dart';
import 'package:proyecto_agro/features/profile/presentation/views/profile_orders_view.dart';

import 'package:proyecto_agro/features/products/presentation/views/product_create_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_edit_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_detail_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_inventory_view.dart';

import 'product_delete_test.dart' show DeleteTestSupabase;
import 'inventory_test_support.dart';

// El componente usa referencias en memoria; el caché nativo se prueba por separado.
class _PublicationsRepository extends ProductsRepository {
  _PublicationsRepository({required super.supabaseService});
  @override
  MemoryInventoryJournal inventoryJournal(String account, String productId) =>
      MemoryInventoryJournal();
  static const categoryRows = [
    {'id_categoria': 1, 'nombre_categoria': 'Hortalizas'},
    {'id_categoria': 2, 'nombre_categoria': 'Tuberculos'},
    {'id_categoria': 3, 'nombre_categoria': 'Legumbres'},
    {'id_categoria': 4, 'nombre_categoria': 'Frutas'},
    {'id_categoria': 5, 'nombre_categoria': 'Cafe y cacao'},
  ];
  @override
  Future<List<AgriculturalCategory>> getCategories() async =>
      categoryRows.map(AgriculturalCategory.fromMap).toList();
}

// El detalle ajeno consulta el contacto sin abrir un canal real de Supabase.
class _ContactosLocales extends ContactRequestsRepository {
  _ContactosLocales({required super.supabaseService});

  @override
  Stream<void> changes(String account) => const Stream.empty();

  @override
  Future<ContactRequest?> readProductContact({
    required String account,
    required String productId,
  }) async => null;
}

void main() {
  late SupabaseClient client;
  late DeleteTestSupabase supabase;
  late AuthViewModel auth;
  late ProductsViewModel vm;
  var calls = 0;
  var guidanceCalls = 0;
  var emptyRows = false;
  var transitions = 0;
  var phaseEnabled = true;
  Completer<void>? pendingCatalogue;
  Completer<void>? pendingSummary;
  late List<Map<String, dynamic>> rows;
  List<Map<String, dynamic>>? summaryRows;
  final summaryRequests = <List<dynamic>>[];
  late List<Map<String, dynamic>> legacyOrders;
  var legacyOrdersRequests = 0;
  var summaryDenied = false;
  Map<String, dynamic>? inventoryRow;
  var inventoryReads = 0;
  final productOrderQueries = <Map<String, String>>[];
  // Permite probar un fallo de lectura privada sin afectar el catalogo.
  var privateProductsError = false;
  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    emptyRows = false;
    calls = 0;
    guidanceCalls = 0;
    transitions = 0;
    phaseEnabled = true;
    pendingCatalogue = null;
    pendingSummary = null;
    summaryRows = null;
    summaryRequests.clear();
    legacyOrders = [];
    legacyOrdersRequests = 0;
    summaryDenied = false;
    inventoryRow = null;
    inventoryReads = 0;
    productOrderQueries.clear();
    privateProductsError = false;
    rows = [
      for (var i = 0; i < 2; i++)
        {
          'id_producto': 'p$i',
          'id_productor': 'owner',
          'id_categoria': i + 1,
          'id_fase_actual': 1,
          'nombre_producto': i == 0 ? 'Tomates' : 'Papas',
          'cantidad_disponible': 5,
          'unidad_medida': 'kg',
          'precio_unitario': 2,
          'estado_publicacion': i == 0,
          'categoria': {
            'nombre_categoria': i == 0 ? 'Hortalizas' : 'Tuberculos',
          },
          'fase': {'nombre_fase': 'Preventa'},
          'fotografias_producto': [],
        },
    ];
    client = SupabaseClient(
      'https://example.supabase.co',
      'fake',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        if (r.url.path.endsWith('/agro_contexto_revision_comercial')) {
          guidanceCalls++;
          return http.Response('{"code":"PGRST202","message":"RPC ausente"}',404,request:r);
        }
        calls++;
        if (r.url.path.endsWith('/productos') &&
            !(r.url.queryParameters['id_productor'] ?? '').startsWith('eq.')) {
          await pendingCatalogue?.future;
        }
        if (privateProductsError &&
            r.url.path.endsWith('/productos') &&
            r.url.queryParameters.containsKey('id_productor')) {
          return http.Response(
            jsonEncode({
              'code': '42501',
              'message': 'permission denied for table productos',
            }),
            403,
            request: r,
          );
        }
        Object body;
        if (r.url.path.endsWith('/agro_consultar_inventario')) {
          inventoryReads++;
          body = inventoryRow ??
              {
                'id_producto': 'p0',
                'cantidad_disponible': rows.first['cantidad_disponible'],
                'unidad_medida': 'kg',
                'incorporado': rows.first['id_fase_actual'] != 1,
              };
        } else if (r.url.path.endsWith('/pedidos')) {
          productOrderQueries.add(r.url.queryParameters);
          body = [
            {
              'id_pedido': 'pedido-de-p0',
              'id_productor': 'owner',
              'id_comprador': 'buyer',
              'estado_pedido': 'confirmado',
              'monto_total': 4,
              'detalles_pedido': [
                {
                  'cantidad_solicitada': 2,
                  'productos': {'nombre_producto': 'Tomates'},
                },
              ],
            },
          ];
        } else if (r.url.path.endsWith('/agro_resumir_mis_publicaciones')) {
          final args = jsonDecode(r.body) as Map;
          summaryRequests.add(args['p_productos'] as List);
          await pendingSummary?.future;
          if (summaryDenied || summaryRows == null) {
            return http.Response(
              jsonEncode({
                'code': summaryDenied ? '42501' : 'PGRST202',
                'message': 'Resumen no disponible',
              }),
              summaryDenied ? 403 : 404,
              request: r,
            );
          }
          body = summaryRows!;
        } else if (r.url.path.endsWith('/detalles_pedido')) {
          legacyOrdersRequests++;
          expect(r.url.queryParameters['pedidos.id_productor'], 'eq.owner');
          expect(r.url.queryParameters['id_producto'], startsWith('in.'));
          return http.Response(
            jsonEncode(legacyOrders),
            200,
            request: r,
            headers: {
              'content-type': 'application/json; charset=utf-8',
              'content-range': legacyOrders.isEmpty
                  ? '*/0'
                  : '0-${legacyOrders.length - 1}/${legacyOrders.length}',
            },
          );
        } else if (r.url.path.endsWith('/productos_favoritos')) {
          body = [];
        } else if (r.url.path.endsWith('/usuarios')) {
          body = {
            'id_usuario': 'owner',
            'tipos_usuario': {'nombre_tipo': 'producer'},
          };
        } else if (r.url.path.endsWith('/fases_comercializacion')) {
          body = {
            'id_fase': r.url.queryParameters['nombre_fase'] == 'ilike.Preventa'
                ? 1
                : 87,
          };
        } else if (r.url.path.endsWith('/agro_pasar_a_venta_directa')) {
          transitions++;
          if (!phaseEnabled) {
            return http.Response(
              jsonEncode({'code': 'PGRST202', 'message': 'missing function'}),
              404,
              request: r,
            );
          }
          final values = jsonDecode(r.body) as Map;
          rows.first.addAll({
            'id_fase_actual': 87,
            'fase': {'nombre_fase': 'Venta directa'},
            'cantidad_disponible': values['p_cantidad'],
            'precio_unitario': values['p_precio'],
          });
          body = {
            ...rows.first,
            'fase_anterior': 1,
            'historial_registrado': true,
          };
        } else if (r.url.path.endsWith('/categorias_agricolas')) {
          body = _PublicationsRepository.categoryRows;
        } else {
          body = r.url.queryParameters.containsKey('id_producto')
              ? rows.first
              : emptyRows
              ? []
              : rows
                    .where(
                      (row) =>
                          r.url.queryParameters.containsKey('id_productor') ||
                          row['estado_publicacion'] == true,
                    )
                    .toList();
        }
        // La respuesta simulada conserva los caracteres UTF-8.
        return http.Response(
          jsonEncode(body),
          200,
          request: r,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    supabase = DeleteTestSupabase(client);
    auth = AuthViewModel(
      supabaseService: supabase,
      profileRepository: ProfileRepository(supabaseService: supabase),
    );
    await auth.initialLoad;
    vm = ProductsViewModel(
      productsRepository: _PublicationsRepository(supabaseService: supabase),
    );
    addTearDown(() async {
      auth.dispose();
      vm.dispose();
      await client.dispose();
    });
  });

  Future<int Function()> open(
    WidgetTester tester, {
    bool empty = false,
    double width = 390,
    double height = 1400,
    double scale = 1,
    Widget? page,
    GoRouter? router,
  }) async {
    tester.view.resetPhysicalSize();
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    emptyRows = empty;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ContactRequestsRepository>(
            create: (_) => _ContactosLocales(supabaseService: supabase),
          ),
          ChangeNotifierProvider<AuthViewModel>.value(value: auth),
          ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
          ChangeNotifierProvider(
            create: (_) => FavoritesViewModel(
              repository: FavoritesRepository(supabaseService: supabase),
            ),
          ),
        ],
        child: router != null
            ? MaterialApp.router(routerConfig: router)
            : MaterialApp(
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: page ?? const ProductsCatalogView(),
              ),
      ),
    );
    await tester.pumpAndSettle();
    if (page == null) {
      await tester.tap(find.text('Mis publicaciones'));
    }
    await tester.pumpAndSettle();
    return () => calls;
  }

  List<String> names(WidgetTester tester) => tester
      .widgetList<ProductCard>(find.byType(ProductCard))
      .map((c) => c.product.name)
      .toList();

  testWidgets('búsqueda rápida mantiene campo, foco y último texto durante la carga en móvil', (tester) async {
    final requests = await open(tester, width: 320, height: 568, page: const ProductsCatalogView());
    final before = requests();
    final pending = pendingCatalogue = Completer<void>();
    await tester.enterText(find.byType(TextField), 'Mora');
    await tester.pump(const Duration(milliseconds: 410));
    await tester.pump();
    expect(requests(), before + 1);
    expect(find.text('0 productos'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField), 'Papa');
    await tester.pump(const Duration(milliseconds: 410));
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'Papa');
    expect(field.focusNode!.hasFocus, isTrue);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AgroModuleLoading), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Papa');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('el catálogo espera los productos con un aviso estático', (
    tester,
  ) async {
    final loading = pendingCatalogue = Completer<void>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthViewModel>.value(value: auth),
          ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
        ],
        child: const MaterialApp(home: ProductsCatalogView()),
      ),
    );
    await tester.pump();
    expect(find.byType(AgroModuleLoading), findsOneWidget);
    expect(find.text('Publicaciones agrícolas'), findsOneWidget);
    expect(find.byType(ProductCard), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Cargando productos…'), findsOneWidget);
    expect(find.byType(AgroLift), findsNothing);

    loading.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AgroModuleLoading), findsNothing);
    expect(find.text('Publicaciones agrícolas'), findsOneWidget);
  });

  testWidgets('publicaciones en dos columnas con gestion dentro del editor', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/products',
      routes: [
        GoRoute(
          path: '/products',
          builder: (_, _) => const ProductsCatalogView(initialMine: true),
        ),
        GoRoute(
          path: '/products/:id',
          builder: (_, state) => Scaffold(
            body: Text('Detalle de ${state.pathParameters['id']}'),
          ),
        ),
        GoRoute(
          path: '/products/:id/edit',
          builder: (_, state) =>
              ProductEditView(productId: state.pathParameters['id']!),
        ),
      ],
    );
    addTearDown(router.dispose);
    await open(tester, router: router, page: const ProductsCatalogView());

    final cards = find.byType(ProductCard);
    expect(cards, findsNWidgets(2));
    expect(
      tester.getTopLeft(cards.at(0)).dy,
      tester.getTopLeft(cards.at(1)).dy,
    );
    expect(tester.getSize(cards.at(0)), tester.getSize(cards.at(1)));
    expect(find.text('Ocultar producto'), findsNothing);
    expect(find.text('Eliminar definitivamente'), findsNothing);

    expect(find.byType(ChoiceChip), findsNothing);
    await tester.tap(find.byKey(const Key('catalogue-categories')));
    await tester.pumpAndSettle();
    final lastCategory = find.widgetWithText(ListTile, 'Cafe y cacao');
    await tester.ensureVisible(lastCategory);
    expect(lastCategory, findsOneWidget);
    await tester.tap(find.byTooltip('Cancelar filtros'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Gestionar').first);
    await tester.pumpAndSettle();
    expect(find.text('Detalle de p0'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Más acciones para Tomates'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editar publicación'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductEditView), findsOneWidget);
    final hide = find.text('Ocultar producto');
    await tester.ensureVisible(hide);
    await tester.tap(hide);
    await tester.pumpAndSettle();
    expect(find.text('¿Ocultar producto?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancelar').last);
    await tester.pumpAndSettle();

    final remove = find.text('Eliminar definitivamente');
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text('¿Eliminar producto definitivamente?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancelar').last);
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(names(tester), containsAll(['Tomates', 'Papas']));
  });

  // Verifica geometria y reintento real con el boton de publicar siempre accesible.
  for (final scale in [1.0, 1.5]) {
    testWidgets('error privado sin superposicion en 320x568, escala $scale', (
      tester,
    ) async {
      privateProductsError = true;
      await open(tester, width: 320, height: 568, scale: scale);
      expect(vm.myStatus, ProductsStatus.error);
      final retry = find.widgetWithText(FilledButton, 'Reintentar');
      final publish = find.byType(FloatingActionButton);
      await tester.scrollUntilVisible(
        retry,
        100,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(retry.hitTestable(), findsOneWidget);
      expect(publish.hitTestable(), findsOneWidget);
      expect(tester.getRect(retry).overlaps(tester.getRect(publish)), isFalse);
      expect(tester.takeException(), isNull);
      privateProductsError = false;
      // Recupera a vacio para aislar esta regresion del layout de tarjetas con acciones.
      emptyRows = true;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(vm.myStatus, ProductsStatus.ready);
      expect(vm.myProducts, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  Future<void> filter(
    WidgetTester tester,
    String label, {
    bool category = false,
  }) async {
    final button = find.byKey(
      Key(category ? 'catalogue-categories' : 'catalogue-filters'),
    );
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    final option = find.widgetWithText(ListTile, label);
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.tap(find.text('Mostrar resultados'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'resumen completo y filtros combinados sin consultar otra vez Supabase',
    (tester) async {
      final calls = await open(tester);
      final before = calls();
      expect(names(tester), containsAll(['Tomates', 'Papas']));
      expect(find.text('Preventa · Visible'), findsOneWidget);
      expect(find.text('Preventa · Oculta'), findsOneWidget);
      await filter(tester, 'Visibles 1');
      expect(names(tester), ['Tomates']);
      await filter(tester, 'Ocultos 1');
      expect(names(tester), ['Papas']);
      await tester.enterText(find.byType(TextField), 'tuberculos');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Cerrar recientes'));
      await tester.pumpAndSettle();
      expect(names(tester), ['Papas']);
      await filter(tester, 'Hortalizas', category: true);
      expect(find.text('No encontramos resultados'), findsOneWidget);
      expect(find.text('Crear primera publicacion'), findsNothing);
      await tester.enterText(find.byType(TextField), '');
      await filter(tester, 'Todos 2');
      expect(names(tester), ['Tomates']);
      expect(calls(), before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('lista vacia ofrece crear la primera publicacion', (
    tester,
  ) async {
    await open(tester, empty: true);
    expect(find.text('0 productos'), findsOneWidget);
    expect(find.text('Aun no tienes publicaciones'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Crear primera publicacion'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'fase y visibilidad se combinan y se conservan al volver del detalle',
    (tester) async {
      rows[0]['fase'] = {'nombre_fase': 'Venta directa'};
      rows[1]['fase'] = {'nombre_fase': 'Canales alternativos'};
      final router = GoRouter(
        initialLocation: '/products',
        routes: [
          GoRoute(
            path: '/products',
            builder: (_, _) => const ProductsCatalogView(initialMine: true),
          ),
          GoRoute(
            path: '/products/:id',
            builder: (_, state) => Scaffold(
              body: Text('Detalle de ${state.pathParameters['id']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await open(tester, router: router);
      await filter(tester, 'Venta directa');
      expect(names(tester), ['Tomates']);
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Gestionar'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Gestionar'));
      await tester.pumpAndSettle();
      expect(find.text('Detalle de p0'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Venta directa'), findsOneWidget);
      await filter(tester, 'Canales alternativos');
      expect(names(tester), ['Papas']);
      await filter(tester, 'Visibles 1');
      expect(find.text('No encontramos resultados'), findsOneWidget);
      expect(find.byType(ProductCard), findsNothing);
      await filter(tester, 'Ocultos 1');
      expect(names(tester), ['Papas']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'paneles aplican una consulta y cancelar o editar borrador no consulta',
    (tester) async {
      final calls = await open(tester, page: const ProductsCatalogView());
      final before = calls();
      await tester.tap(find.byKey(const Key('catalogue-filters')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Venta directa'));
      expect(calls(), before);
      await tester.tap(find.byTooltip('Cancelar filtros'));
      await tester.pumpAndSettle();
      expect(find.byType(InputChip), findsNothing);
      expect(calls(), before);
      await filter(tester, 'Venta directa');
      expect(calls(), before + 1);
      expect(find.widgetWithText(InputChip, 'Venta directa'), findsOneWidget);
      expect(find.text('No encontramos resultados'), findsOneWidget);
      await tester.ensureVisible(find.text('Restablecer filtros'));
      await tester.tap(find.text('Restablecer filtros'));
      await tester.pumpAndSettle();
      expect(find.byType(InputChip), findsNothing);
      expect(calls(), before + 2);
    },
  );

  testWidgets('resumen y tarjetas se adaptan a escritorio y texto ampliado', (
    tester,
  ) async {
    await open(tester, width: 1100, scale: 1.8);
    expect(find.text('2 productos'), findsOneWidget);
    await filter(tester, 'Visibles 1');
    expect(tester.takeException(), isNull);
  });

  // Las fases conservan la cantidad adecuada y cargan el resumen en un solo lote.
  testWidgets('HAB-03.1 distingue fases y acciones con el resumen del servidor', (
    tester,
  ) async {
    rows[0]['fase'] = {'nombre_fase': 'Venta directa'};
    rows.addAll([
      {
        ...rows[1],
        'id_producto': 'p2',
        'nombre_producto': 'Maíz',
        'fase': {'nombre_fase': 'Canales alternativos'},
      },
      {
        ...rows[1],
        'id_producto': 'p3',
        'nombre_producto': 'Vainas',
        'fase': {'nombre_fase': 'Aprovechamiento orgánico'},
      },
    ]);
    summaryRows = [
      {
        'id_producto': 'p0',
        'id_productor': 'owner',
        'id_fase_actual': 1,
        'unidad_medida': 'kg',
        'disponible': 4,
        'reservado': 1.25,
        'pedidos_activos': 2,
      },
      {
        'id_producto': 'p2',
        'id_productor': 'owner',
        'id_fase_actual': 1,
        'unidad_medida': 'kg',
        'disponible': 0,
        'reservado': 0,
        'pedidos_activos': 0,
        'operaciones': {
          'inventario': {'habilitada': true},
        },
      },
      {
        'id_producto': 'p3',
        'id_productor': 'owner',
        'id_fase_actual': 1,
        'unidad_medida': 'kg',
        'cantidad_organica': 7,
        'oferta_organica_activa': true,
      },
    ];
    await open(tester, height: 2600, scale: 1.4);
    expect(summaryRequests, [
      ['p0', 'p2', 'p3'],
    ]);
    expect(legacyOrdersRequests, 0);
    expect(find.text('Venta directa · Visible'), findsOneWidget);
    expect(find.text('Disponible: 4 kg'), findsOneWidget);
    expect(find.text('Reservado: 1,25 kg'), findsOneWidget);
    expect(find.text('Pedidos activos: 2'), findsOneWidget);
    expect(find.text('Cosecha estimada: 5 kg'), findsOneWidget);
    expect(find.text('Canales alternativos · Oculta'), findsOneWidget);
    expect(find.text('Disponible: 0 kg'), findsOneWidget);
    expect(find.text('Reservado: 0 kg'), findsOneWidget);
    expect(find.text('Aprovechamiento orgánico · Oculta'), findsOneWidget);
    expect(find.text('No comercializable: 7 kg'), findsOneWidget);
    expect(find.text('Oferta orgánica activa'), findsOneWidget);
    final menu = find.byTooltip('Más acciones para Maíz');
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Editar publicación'), findsOneWidget);
    expect(find.text('Gestionar inventario'), inventoryEnabled ? findsOneWidget : findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HAB-03.1 la carga del resumen mantiene las tarjetas visibles', (
    tester,
  ) async {
    rows[0]['fase'] = {'nombre_fase': 'Venta directa'};
    pendingSummary = Completer<void>();
    summaryRows = [
      {
        'id_producto': 'p0',
        'id_productor': 'otra-cuenta',
        'id_fase_actual': 1,
        'unidad_medida': 'kg',
        'disponible': 5,
        'reservado': 0,
        'pedidos_activos': 0,
      },
    ];
    await open(tester);
    expect(find.text('Tomates'), findsOneWidget);
    expect(find.text('Reservado: Consultando…'), findsOneWidget);
    expect(find.text('Pedidos activos: 0'), findsNothing);
    pendingSummary!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Reservado: No disponible'), findsOneWidget);
    expect(find.text('Cantidad registrada: 5 kg'), findsOneWidget);
    expect(find.text('Pedidos activos: 0'), findsNothing);
  });

  testWidgets('HAB-03.1 el esquema previo conserva conteos y omite reservas inciertas', (
    tester,
  ) async {
    for (final row in rows) {
      row['fase'] = {'nombre_fase': 'Venta directa'};
    }
    Map<String, dynamic> order(String product, String id, String state) => {
      'id_producto': product,
      'unidad_pactada': 'kg',
      'cantidad_solicitada': 2,
      'pedidos': {
        'id_pedido': id,
        'id_productor': 'owner',
        'id_negociacion': 'acuerdo-$id',
        'estado_pedido': state,
      },
    };
    legacyOrders = [
      order('p0', 'a', 'confirmado'),
      order('p0', 'a', 'confirmado'),
      order('p1', 'b', 'cancelacion_solicitada'),
    ];
    await open(tester);
    expect(summaryRequests, [
      ['p0', 'p1'],
    ]);
    expect(legacyOrdersRequests, 1);
    expect(find.text('Pedidos activos: 1'), findsNWidgets(2));
    expect(find.text('Reservado: 2 kg'), findsOneWidget);
    expect(find.text('Reservado: No disponible'), findsOneWidget);
    expect(find.text('Disponible: No disponible'), findsNWidgets(2));
  });

  testWidgets('HAB-03.1 una denegación mantiene el resumen sin datos privados', (
    tester,
  ) async {
    rows[0]['fase'] = {'nombre_fase': 'Venta directa'};
    summaryDenied = true;
    await open(tester);
    expect(summaryRequests, hasLength(1));
    expect(legacyOrdersRequests, 0);
    expect(find.text('Reservado: No disponible'), findsOneWidget);
    expect(find.text('Pedidos activos: No disponible'), findsOneWidget);
    expect(find.text('Pedidos activos: 0'), findsNothing);
  });

  ProductDetailView detailOfFirstProduct() => ProductDetailView(
    productId: 'p0',
    producerLocation: Future.value(null),
    producerAvatar: Future.value(null),
  );

  testWidgets(
    'abrir inventario desde una rama no conserva otro encabezado visible',
    (tester) async {
      await open(
        tester,
        page: Scaffold(
          appBar: AppBar(title: const Text('Catálogo del productor')),
          body: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => ProductInventoryView.openForProduct(
                    context,
                    AgriculturalProduct.fromMap(rows.first),
                  ),
                  child: const Text('Abrir inventario'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir inventario'));
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Catálogo del productor'), findsNothing);
      expect(find.byType(ProductInventoryView), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Catálogo del productor'), findsOneWidget);
      expect(find.text('Abrir inventario'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    skip: !inventoryEnabled,
  );

  for (final size in [const Size(320, 568), const Size(760, 500)]) {
    testWidgets(
      'detalle público compacto conserva descripción y consultas en $size',
      (tester) async {
        rows[0]['descripcion'] = 'Cosecha local.\n\nDescripción generada y revisada por el productor.';
        await open(
          tester,
          width: size.width,
          height: size.height,
          scale: 1.4,
          page: detailOfFirstProduct(),
        );
        final before = calls;
        final scroll = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('Descripción'),
          120,
          scrollable: scroll,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Descripción'));
        await tester.pumpAndSettle();
        expect(find.text(rows[0]['descripcion'] as String), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.drag(scroll, const Offset(0, 500));
        await tester.pumpAndSettle();
        expect(calls, before);
        expect(guidanceCalls, lessThanOrEqualTo(1));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('HAB-03.2 muestra inventario real y bloquea el cambio con reservas', (
    tester,
  ) async {
    rows[0]['fase'] = {'nombre_fase': 'Venta directa'};
    inventoryRow = {
      'id_producto': 'p0',
      'cantidad_disponible': 3,
      'unidad_medida': 'kg',
      'incorporado': true,
      'operaciones': {
        'inventario': {'habilitada': false, 'motivo': 'operacion_pausada'},
        'ventas_externas': {'habilitada': false, 'motivo': 'operacion_pausada'},
      },
    };
    summaryRows = [
      {
        'id_producto': 'p0',
        'id_productor': 'owner',
        'id_fase_actual': 1,
        'unidad_medida': 'kg',
        'disponible': 3,
        'reservado': 2,
      },
    ];
    await open(tester, height: 1800, page: detailOfFirstProduct());
    expect(tester.getTopLeft(find.text('Venta directa · Visible')).dy,
      lessThan(tester.getTopLeft(find.text('Inventario')).dy));
    expect(find.text('Disponible: 3 kg'), findsOneWidget);
    expect(find.text('Reservado: 2 kg'), findsOneWidget);
    expect(
      find.text('Los movimientos de inventario están temporalmente pausados.'),
      findsOneWidget,
    );
    expect(
      find.text('Esta operación está temporalmente pausada.'),
      findsNothing,
    );
    expect(find.text('Registrar venta fuera de Agro+'), findsNothing);
    expect(find.text('Pasar a Canales alternativos'), findsNothing);
    expect(find.text('Resuelve los pedidos con reservas antes de cambiar la fase.'), findsOneWidget);
    expect(find.text('Historial'), findsOneWidget);
    expect(find.text('Pedidos asociados'), findsOneWidget);
    expect(find.text('Editar información'), findsOneWidget);
    expect(find.text('Actualizar cantidad registrada'), findsNothing);
    expect(inventoryReads, 1);
    expect(summaryRequests, [
      ['p0'],
    ]);
  });

  testWidgets('HAB-03.2 una cuenta ajena no consulta el inventario privado', (
    tester,
  ) async {
    rows[0]['id_productor'] = 'otro-productor';
    rows[0]['fase'] = {'nombre_fase': 'Venta directa'};
    rows[0]['unidad_medida'] = 'kg';
    rows[0]['precio_unitario'] = 3.125;
    await open(tester, page: detailOfFirstProduct());
    expect(find.text('Tomates'), findsOneWidget);
    expect(find.text('\$3.125/kg'), findsOneWidget);
    expect(find.text('Lote anunciado'), findsOneWidget);
    expect(find.textContaining('no confirma stock libre'), findsOneWidget);
    expect(find.text('Pedidos asociados'), findsNothing);
    expect(find.text('Editar información'), findsNothing);
    expect(inventoryReads, 0);
    expect(summaryRequests, isEmpty);
  });

  testWidgets('HAB-03.2 los pedidos asociados se filtran por productor e ID', (
    tester,
  ) async {
    await open(
      tester,
      page: ProfileOrdersView(
        productId: 'p0',
        repository: ProfileOrdersRepository(supabaseService: supabase),
      ),
    );
    expect(find.text('Pedidos asociados'), findsOneWidget);
    expect(find.text('Tomates'), findsOneWidget);
    final query = productOrderQueries.single;
    expect(query['id_productor'], 'eq.owner');
    expect(query['detalles_pedido.id_producto'], 'eq.p0');
    expect(query['select'], contains('detalles_pedido!inner'));
  });

  for (final entry in <String, Widget>{
    'crear': const ProductCreateView(),
    'editar': const ProductEditView(productId: 'p0'),
    'cantidad': const ProductEditView(productId: 'p0', quantityOnly: true),
    'detalle': ProductDetailView(
      productId: 'p0',
      producerLocation: Future.value(null),
      producerAvatar: Future.value(null),
    ),
  }.entries) {
    testWidgets('${entry.key} en movil pequeno con texto ampliado', (
      tester,
    ) async {
      await open(
        tester,
        width: 320,
        height: 800,
        scale: 1.5,
        page: entry.value,
      );
      expect(tester.takeException(), isNull);
      if (entry.key == 'detalle' || entry.key == 'cantidad') {
        expect(find.text('Tomates'), findsWidgets);
        if (entry.key == 'detalle') {
          expect(find.text('Preventa · Visible'), findsOneWidget);
        }
      } else {
        expect(find.byType(TextFormField), findsWidgets);
      }
      final scroll = find.byType(Scrollable).first;
      await tester.drag(scroll, const Offset(0, -650));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (entry.key == 'detalle') {
        await tester.scrollUntilVisible(
          find.text('Visibilidad'),
          180,
          scrollable: scroll,
        );
        expect(find.text('Visibilidad'), findsOneWidget);
      }
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (entry.key == 'editar' || entry.key == 'cantidad') {
        final label = entry.key == 'editar'
            ? 'Guardar cambios'
            : 'Guardar cantidad';
        if (entry.key == 'cantidad') {
          await tester.scrollUntilVisible(
            find.text(label),
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
        }
        expect(tester.getRect(find.text(label)).bottom, lessThanOrEqualTo(520));
      }
    });
  }
  for (final enabled in [true, false]) {
    testWidgets(
      'transicion confirma servidor y refresca detalle, habilitada=$enabled',
      (tester) async {
        phaseEnabled = enabled;
        await open(
          tester,
          width: 390,
          page: ProductDetailView(
            productId: 'p0',
            producerLocation: Future.value(null),
            producerAvatar: Future.value(null),
          ),
        );
        final button = find.widgetWithText(
          FilledButton,
          'Pasar a Venta directa',
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        // El formulario exige disponibilidad y conserva la unidad sin selector editable.
        expect(
          find.byKey(const ValueKey('direct-sale-quantity')),
          findsOneWidget,
        );
        final checkbox = find.byType(CheckboxListTile);
        await tester.ensureVisible(checkbox);
        await tester.tap(checkbox);
        await tester.pumpAndSettle();
        final review = find.widgetWithText(FilledButton, 'Revisar cambio');
        await tester.ensureVisible(review);
        await tester.tap(review);
        await tester.pumpAndSettle();
        expect(find.text('¿Cambiar a Venta directa?'), findsOneWidget);
        // Cancelar la confirmacion final no envia ninguna escritura.
        await tester.tap(find.widgetWithText(TextButton, 'Cancelar').last);
        await tester.pumpAndSettle();
        expect(transitions, 0);
        await tester.tap(review);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirmar cambio'));
        await tester.pumpAndSettle();
        expect(transitions, 1);
        if (enabled) {
          expect(
            find.text('Producto actualizado a Venta directa'),
            findsOneWidget,
          );
          expect(
            find.widgetWithText(FilledButton, 'Pasar a Venta directa'),
            findsNothing,
          );
          expect(find.textContaining('Disponible:'), findsOneWidget);
        } else {
          expect(
            find.textContaining('La transicion aun no esta habilitada'),
            findsOneWidget,
          );
          expect(
            find.text('Producto actualizado a Venta directa'),
            findsNothing,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
