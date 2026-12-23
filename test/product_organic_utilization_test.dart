import 'package:google_fonts/google_fonts.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_detail_view.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show DebugPrintCallback;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_category.dart';
import 'package:proyecto_agro/features/products/data/services/product_service.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/organic_recommendations.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_phase_section.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';

import 'product_delete_test.dart' show DeleteTestSupabase;

// El cambio de fase no verifica el caché nativo; la referencia simulada ya es vacía.
class _PhaseUiRepository extends ProductsRepository {
  _PhaseUiRepository({required super.supabaseService});
  @override
  Future<List<AgriculturalCategory>> getCategories() async => [];
}

void main() {
  late SupabaseClient client;
  late DeleteTestSupabase supabase;
  late ProductsRepository repository;
  late Map<String, dynamic> row;
  late List<http.Request> requests;
  var role = 'producer';
  var history = 0;
  var validHistory = true;
  String? rpcError;
  String? readErrorPath;
  Map<String, Object?> responseOverrides = {};
  bool listResponse = false;
  late List<String> diagnostics;
  late DebugPrintCallback originalDebugPrint;
  void captureDiagnostics() {
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) diagnostics.add(message);
    };
  }

  var recommendationsError = false;
  List<Map<String, dynamic>> recommendations = [];
  Completer<void>? waiting;
  Completer<void>? recommendationsWait;
  setUp(() {
    role = 'producer';
    history = 0;
    validHistory = true;
    rpcError = null;
    readErrorPath = null;
    responseOverrides = {};
    listResponse = false;
    diagnostics = [];
    originalDebugPrint = debugPrint;
    recommendationsError = false;
    recommendations = [];
    waiting = null;
    recommendationsWait = null;
    requests = [];
    row = {
      'id_producto': 'p1',
      'id_productor': 'owner',
      'id_categoria': 1,
      'id_fase_actual': 909,
      'nombre_producto': 'Tomates',
      'cantidad_disponible': 8,
      'precio_unitario': 2,
      'unidad_medida': 'kg',
      'estado_publicacion': true,
      'categoria': {'nombre_categoria': 'Hortalizas'},
      'fase': {'nombre_fase': 'Canales alternativos'},
      'fotografias_producto': [
        {
          'id_fotografia': 'photo1',
          'url_fotografia': 'https://example.com/photo.jpg',
        },
      ],
    };
    client = SupabaseClient(
      'https://example.supabase.co',
      'fake',
      httpClient: MockClient((r) async {
        requests.add(r);
        Object body;
        var status = 200;
        if (readErrorPath != null && r.url.path.endsWith(readErrorPath!)) {
          status = 403;
          body = {
            'code': '42501',
            'message': 'private-owner private-product secret-token',
            'details': 'Tomates 8 kg',
            'hint': 'private-owner',
          };
        } else if (r.url.path.endsWith('/usuarios')) {
          body = {
            'id_usuario': 'owner',
            'tipos_usuario': {'nombre_tipo': role},
          };
        } else if (r.url.path.endsWith('/fases_comercializacion')) {
          body = {
            'id_fase':
                r.url.queryParameters['nombre_fase'] ==
                    'ilike.Canales alternativos'
                ? 909
                : 1234,
          };
        } else if (r.url.path.endsWith(
          '/agro_pasar_a_aprovechamiento_organico',
        )) {
          await waiting?.future;
          if (rpcError != null) {
            status = 400;
            body = {
              'code': rpcError,
              'message': 'private-owner private-product secret-token',
              'details': 'Tomates 8 kg',
              'hint': 'private-owner',
            };
          } else {
            expect(jsonDecode(r.body), {
              'p_id_producto': 'p1',
              'p_fase_esperada': 909,
              'p_confirmado': true,
            });
            row = {
              ...row,
              'id_fase_actual': 1234,
              'estado_publicacion': false,
              'fase': {'nombre_fase': 'Aprovechamiento orgánico'},
            };
            history++;
            body = {
              ...row,
              'fase_anterior': 909,
              'historial_registrado': validHistory,
              ...responseOverrides,
            };
          }
          if (listResponse) body = [body];
        } else if (r.url.path.endsWith('/alternativas_aprovechamiento')) {
          await recommendationsWait?.future;
          expect(
            r.url.queryParameters['or'],
            '(id_categoria.eq.1,id_categoria.is.null)',
          );
          expect(
            r.url.queryParameters['select'],
            'titulo_recomendacion,descripcion_proceso,id_categoria',
          );
          if (recommendationsError) {
            status = 403;
            body = {'code': '42501', 'message': 'denied'};
          } else {
            body = recommendations;
          }
        } else if (r.url.path.endsWith('/categorias_agricolas')) {
          body = [];
        } else {
          body = r.url.queryParameters.containsKey('id_producto')
              ? row
              : (r.url.queryParameters['id_productor'] ?? '').startsWith(
                      'eq.',
                    ) ||
                    row['estado_publicacion'] == true
              ? [row]
              : [];
        }
        return http.Response(
          jsonEncode(body),
          status,
          request: r,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    supabase = DeleteTestSupabase(client);
    repository = ProductsRepository(supabaseService: supabase);
  });
  tearDown(() async {
    debugPrint = originalDebugPrint;
    await client.dispose();
  });
  for (final entry in {
    '/usuarios': 'lectura del perfil',
    '/productos': 'lectura del producto',
    '/fases_comercializacion': 'lectura de la fase Canales alternativos',
  }.entries) {
    test('diagnostica rechazo durante $entry sin datos privados', () async {
      captureDiagnostics();
      readErrorPath = entry.key;
      await expectLater(
        repository.transitionToOrganic('p1'),
        throwsA(isA<ProductPhaseException>()),
      );
      final log = diagnostics.join(' ');
      expect(log, contains('PostgrestException; etapa=${entry.value}'));
      expect(log, contains('code=42501'));
      expect(log, isNot(contains('RPC completada')));
      expect(log, isNot(contains('private-')));
      expect(log, isNot(contains('secret-token')));
      expect(log, isNot(contains('Tomates')));
      expect(history, 0);
    });
  }
  test(
    'rechazo de RPC registra etapa y código sin message/details/hint',
    () async {
      captureDiagnostics();
      rpcError = '23514';
      await expectLater(
        repository.transitionToOrganic('p1'),
        throwsA(isA<ProductPhaseException>()),
      );
      final log = diagnostics.join(' ');
      expect(
        log,
        contains(
          'PostgrestException; etapa=llamada a agro_pasar_a_aprovechamiento_organico; code=23514',
        ),
      );
      expect(log, isNot(contains('private-')));
      expect(log, isNot(contains('secret-token')));
      expect(log, isNot(contains('Tomates')));
    },
  );
  for (final field in [
    'id_producto',
    'id_fase_actual',
    'fase_anterior',
    'historial_registrado',
    'estado_publicacion',
    'cantidad_disponible',
    'precio_unitario',
    'unidad_medida',
  ]) {
    test('HTTP exitoso con campo incompatible $field se distingue del rechazo', () async {
      captureDiagnostics();
      responseOverrides = {field: 'private-invalid-value'};
      await expectLater(
        repository.transitionToOrganic('p1'),
        throwsA(
          isA<ProductPhaseException>().having(
            (e) => e.message,
            'mensaje',
            contains('Supabase respondió'),
          ),
        ),
      );
      final log = diagnostics.join(' ');
      expect(
        log,
        contains(
          'RPC completada; etapa=validación de respuesta; code=respuesta_incompatible; campos_incompatibles=$field.',
        ),
      );
      expect(log, isNot(contains('PostgrestException')));
      expect(log, isNot(contains('private-invalid-value')));
      expect(log, isNot(contains('owner')));
      expect(history, 1);
    });
  }
  test('HTTP exitoso con lista no se acepta como objeto JSON', () async {
    captureDiagnostics();
    listResponse = true;
    await expectLater(
      repository.transitionToOrganic('p1'),
      throwsA(isA<ProductPhaseException>()),
    );
    expect(diagnostics.join(' '), contains('campos_incompatibles=objeto_json'));
    expect(diagnostics.join(' '), isNot(contains('PostgrestException')));
  });
  test(
    'numeric JSON admite representación entera o decimal sin convertir strings',
    () async {
      captureDiagnostics();
      responseOverrides = {'cantidad_disponible': 8.0, 'precio_unitario': 2.0};
      expect(await repository.transitionToOrganic('p1'), 1234);
      expect(diagnostics, isEmpty);
    },
  );
  test('IDs por nombre, una RPC e historial; conserva datos y fotos', () async {
    final before = Map.of(row);
    expect(await repository.transitionToOrganic('p1'), 1234);
    expect(history, 1);
    for (final key in [
      'cantidad_disponible',
      'precio_unitario',
      'unidad_medida',
      'fotografias_producto',
    ]) {
      expect(row[key], before[key]);
    }
    expect(row['estado_publicacion'], false);
    await expectLater(
      repository.transitionToOrganic('p1'),
      throwsA(isA<ProductPhaseException>()),
    );
    expect(history, 1);
    expect(
      requests.any(
        (r) =>
            r.method == 'PATCH' ||
            r.url.path.endsWith('/historial_fases_producto'),
      ),
      false,
    );
  });
  for (final mode in ['foreign', 'buyer', 'phase', 'signedOut']) {
    test('rechaza $mode sin RPC', () async {
      if (mode == 'foreign') row['id_productor'] = 'other';
      if (mode == 'buyer') role = 'buyer';
      if (mode == 'phase') row['id_fase_actual'] = 1;
      if (mode == 'signedOut') supabase.authenticated = false;
      await expectLater(
        repository.transitionToOrganic('p1'),
        throwsA(isA<ProductPhaseException>()),
      );
      expect(history, 0);
    });
  }
  for (final code in ['PGRST202', '42501', 'P0001', '23514']) {
    test('rechazo remoto $code', () async {
      rpcError = code;
      await expectLater(
        repository.transitionToOrganic('p1'),
        throwsA(isA<ProductPhaseException>()),
      );
      expect(history, 0);
    });
  }
  test(
    'bloquea duplicados y retira del catálogo conservando Mis publicaciones',
    () async {
      final vm = ProductsViewModel(productsRepository: repository);
      addTearDown(vm.dispose);
      await vm.loadCatalogue();
      await vm.loadMyPublications();
      final original = vm.products.single;
      waiting = Completer<void>();
      final operation = vm.transitionToOrganic(original);
      expect(await vm.transitionToOrganic(original), isNull);
      expect(vm.products.single.phaseId, 909);
      waiting!.complete();
      final updated = await operation;
      expect(updated?.isOrganic, true);
      expect(updated?.isPublished, false);
      expect(vm.products, isEmpty);
      expect(vm.myProducts.single.phaseId, 1234);
      expect(vm.myProducts.single.fotografias, original.fotografias);
      expect(history, 1);
    },
  );
  test('impide reactivar una publicación orgánica antes del PATCH', () async {
    row['fase'] = {'nombre_fase': 'Aprovechamiento orgánico'};
    row['estado_publicacion'] = false;
    await expectLater(
      ProductService(supabaseService: supabase).setVisibility('p1', true),
      throwsA(isA<ProductDeleteException>()),
    );
    expect(requests.any((r) => r.method == 'PATCH'), false);
  });
  test('sin historial confirmado mantiene listas locales', () async {
    final vm = ProductsViewModel(productsRepository: repository);
    addTearDown(vm.dispose);
    await vm.loadCatalogue();
    validHistory = false;
    expect(await vm.transitionToOrganic(vm.products.single), isNull);
    expect(vm.products.single.phaseId, 909);
  });
  test('sin recomendación de categoría devuelve una general', () async {
    recommendations = [
      {
        'titulo_recomendacion': 'General A',
        'descripcion_proceso': 'Proceso A',
        'id_categoria': null,
      },
      {
        'titulo_recomendacion': 'General B',
        'descripcion_proceso': 'Proceso B',
        'id_categoria': null,
      },
    ];
    expect(await repository.getOrganicRecommendations(1), [
      recommendations.first,
    ]);
  });
  test('prioriza categoría aunque la general llegue primero', () async {
    recommendations = [
      {
        'titulo_recomendacion': 'General',
        'descripcion_proceso': 'General',
        'id_categoria': null,
      },
      {
        'titulo_recomendacion': 'Compostaje de frutas',
        'descripcion_proceso': 'Uvas descartadas',
        'id_categoria': 1,
      },
    ];
    expect(await repository.getOrganicRecommendations(1), [
      recommendations.last,
    ]);
  });
  for (final organic in [true, false]) {
    testWidgets(
      'detalle propio muestra recomendaciones solo en fase organica: $organic',
      (tester) async {
        GoogleFonts.config.allowRuntimeFetching = false;
        if (organic) {
          row['id_fase_actual'] = 1234;
          row['fase'] = {'nombre_fase': 'Aprovechamiento orgánico'};
          row['estado_publicacion'] = false;
        }
        row['fotografias_producto'] = [];
        recommendations = [
          {
            'id_categoria': null,
            'titulo_recomendacion': 'General',
            'descripcion_proceso': 'Proceso general',
          },
          {
            'id_categoria': 1,
            'titulo_recomendacion': 'Compostaje de frutas',
            'descripcion_proceso': 'Destinar las uvas descartadas al compostaje y retirar etiquetas y restos de empaque.',
          },
        ];
        final vm = ProductsViewModel(productsRepository: repository);
        addTearDown(vm.dispose);
        final auth = AuthViewModel(
          supabaseService: supabase,
          profileRepository: ProfileRepository(supabaseService: supabase),
        );
        addTearDown(auth.dispose);
        await auth.initialLoad;
        await vm.loadMyPublications();
        expect(vm.myProducts.single.isOrganic, organic);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: vm),
              ChangeNotifierProvider.value(value: auth),
            ],
            child: MaterialApp(
              home: ProductDetailView(
                productId: 'p1',
                producerLocation: Future.value(null),
                producerAvatar: Future.value(null),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // El detalle de main construye las secciones conforme se desplazan.
        if (organic) {
          await tester.scrollUntilVisible(
            find.byType(OrganicRecommendations),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
        }
        expect(
          find.byType(OrganicRecommendations),
          organic ? findsOneWidget : findsNothing,
        );
        if (organic) {
          await tester.ensureVisible(find.byType(OrganicRecommendations));
          await tester.pumpAndSettle();
          expect(find.text('Compostaje de frutas'), findsOneWidget);
          expect(
            find.text(recommendations.last['descripcion_proceso'] as String),
            findsOneWidget,
          );
          expect(find.text('Proceso general'), findsNothing);
        }
        expect(tester.takeException(), isNull);
        expect(history, 0);
      },
    );
  }
  testWidgets('recomendaciones: carga, vacío, error, reintento y resultados', (
    tester,
  ) async {
    final vm = ProductsViewModel(productsRepository: repository);
    addTearDown(vm.dispose);
    recommendationsWait = Completer<void>();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: vm,
        child: const MaterialApp(
          home: Scaffold(body: OrganicRecommendations(categoryId: 1)),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    recommendationsWait!.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('No hay recomendaciones'), findsOneWidget);
    // New instance fetches independently of the previous result.
    recommendationsError = true;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: vm,
        child: const MaterialApp(
          home: Scaffold(
            body: OrganicRecommendations(key: ValueKey('error'), categoryId: 1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No pudimos cargar las recomendaciones.'), findsOneWidget);
    recommendationsError = false;
    recommendations = [
      {
        'titulo_recomendacion': 'Compostaje',
        'descripcion_proceso': 'Separar material',
        'id_categoria': 1,
      },
      {
        'titulo_recomendacion': 'General',
        'descripcion_proceso': 'Proceso general',
        'id_categoria': null,
      },
    ];
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Compostaje'), findsOneWidget);
    expect(find.text('Proceso general'), findsNothing);
  });
  testWidgets(
    'solo propietario ve acción, confirma salida y bloquea doble envío',
    (tester) async {
      final vm = ProductsViewModel(productsRepository: _PhaseUiRepository(supabaseService: supabase));
      addTearDown(vm.dispose);
      AgriculturalProduct? changed;
      Future<void> mount(AuthViewModel auth, Map<String, dynamic> data) async {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: vm),
              ChangeNotifierProvider.value(value: auth),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: ProductPhaseSection(
                  product: AgriculturalProduct.fromMap(data),
                  onChanged: (p) => changed = p,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      for (final mode in ['buyer', 'foreign', 'organic', 'owner']) {
        role = mode == 'buyer' ? 'buyer' : 'producer';
        final auth = AuthViewModel(
          supabaseService: supabase,
          profileRepository: ProfileRepository(supabaseService: supabase),
        );
        addTearDown(auth.dispose);
        await auth.initialLoad;
        await mount(auth, {
          ...row,
          if (mode == 'foreign') 'id_productor': 'other',
          if (mode == 'organic')
            'fase': {'nombre_fase': 'Aprovechamiento orgánico'},
        });
        expect(
          find.text('Pasar a Aprovechamiento orgánico'),
          mode == 'owner' ? findsOneWidget : findsNothing,
        );
      }
      await tester.tap(find.text('Pasar a Aprovechamiento orgánico'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('seguirá disponible en Mis publicaciones'),
        findsOneWidget,
      );
      waiting = Completer<void>();
      await tester.tap(find.text('Confirmar cambio'));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Guardando...'),
            )
            .onPressed,
        isNull,
      );
      expect(changed, isNull);
      waiting!.complete();
      await tester.pumpAndSettle();
      expect(changed?.isOrganic, true);
      expect(history, 1);
    },
  );
}
