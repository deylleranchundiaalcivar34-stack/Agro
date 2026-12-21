import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/organic_offer.dart';
import 'package:proyecto_agro/features/products/data/models/phase_proposal.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/organic_offers_repository.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/data/services/organic_offers_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_detail_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/products_catalog_view.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/organic_offer_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _TestSupabase extends SupabaseService {
  _TestSupabase(this._client, {this.userId = 'producer-1'});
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
    this.uid = 'producer-1',
  }) : super(
         supabaseService: supabase,
         profileRepository: ProfileRepository(supabaseService: supabase),
       );

  UserRole role;
  String? uid;
  bool producerMode = false;

  @override
  UserRole get selectedRole => role;

  @override
  bool get isAuthenticated => uid != null;

  @override
  bool get isAdminProducerMode => producerMode;

  @override
  bool get showsProducerNavigation => role == UserRole.producer || producerMode;
}

class _MemoryStorage extends Fake implements SharedPreferencesAsync {
  final values = <String, String>{};
  @override
  Future<String?> getString(String key) async => values[key];
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  Future<void> remove(String key) async => values.remove(key);
}

AgriculturalProduct _organicProduct({
  String id = 'prod-org-1',
  String producerId = 'producer-1',
  String name = 'Residuo de cosecha',
  double quantity = 5,
  ProductUnit unit = ProductUnit.kg,
}) => AgriculturalProduct(
  id: id,
  producerId: producerId,
  categoryId: 1,
  phaseId: 4,
  name: name,
  availableQuantity: quantity,
  unitPrice: 9.50,
  isPublished: false,
  categoryName: 'Hortalizas',
  phaseName: 'Aprovechamiento orgánico',
  unit: unit,
);

void main() {
  SupabaseClient? activeClient;

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    await SharedPreferences.getInstance();
  });

  tearDown(() async {
    await activeClient?.dispose();
    activeClient = null;
  });

  Future<SupabaseClient> makeClient(WidgetTester tester, MockClient mock) =>
      tester
          .runAsync(
            () async => activeClient = SupabaseClient(
              'https://example.supabase.co',
              'fake-key',
              authOptions: const AuthClientOptions(autoRefreshToken: false),
              httpClient: mock,
            ),
          )
          .then((c) => c!);

  testWidgets(
    'con AGRO_ORGANIC_OFFERS_ENABLED=false conserva comportamiento histórico sin llamar nuevas RPC',
    (tester) async {
      final rpcCalls = <String>[];
      final product = _organicProduct();
      final client = await makeClient(
        tester,
        MockClient((request) async {
          final path = request.url.path;
          if (path.contains('/rpc/')) {
            rpcCalls.add(path.split('/rpc/').last);
            if (path.endsWith('/rpc/agro_listar_productos_catalogo')) {
              return http.Response('[]', 200, request: request);
            }
            return http.Response('[]', 200, request: request);
          }
          if (path.endsWith('/usuarios')) {
            return http.Response(
              jsonEncode({
                'id_usuario': 'producer-1',
                'tipos_usuario': {'nombre_tipo': 'producer'},
              }),
              200,
              request: request,
            );
          }
          if (path.endsWith('/productos')) {
            final singleRow = {
              'id_producto': product.id,
              'id_productor': product.producerId,
              'id_categoria': product.categoryId,
              'id_fase_actual': product.phaseId,
              'nombre_producto': product.name,
              'cantidad_disponible': product.availableQuantity,
              'precio_unitario': product.unitPrice,
              'unidad_medida': 'kg',
              'estado_publicacion': false,
              'categoria': {'nombre_categoria': 'Hortalizas'},
              'fase': {'nombre_fase': 'Aprovechamiento orgánico'},
              'fotografias_producto': <Object?>[],
            };
            return http.Response(
              jsonEncode(
                request.url.queryParameters.containsKey('id_producto')
                    ? singleRow
                    : [singleRow],
              ),
              200,
              request: request,
            );
          }
          if (path.endsWith('/alternativas_aprovechamiento')) {
            return http.Response(
              jsonEncode([
                {
                  'titulo_recomendacion': 'Compostaje en hileras',
                  'descripcion_proceso': 'Airear semanalmente.',
                  'id_categoria': 1,
                },
              ]),
              200,
              request: request,
            );
          }
          return http.Response('[]', 200, request: request);
        }),
      );

      expect(organicOffersEnabled, isFalse);
      expect(agriculturalTypesEnabled, isFalse);

      final supabase = _TestSupabase(client, userId: 'producer-1');
      final auth = _TestAuth(
        supabase,
        role: UserRole.producer,
        uid: 'producer-1',
      );
      final vm = ProductsViewModel(
        productsRepository: ProductsRepository(supabaseService: supabase),
      );
      await tester.runAsync(() => vm.loadCategories());
      addTearDown(() {
        auth.dispose();
        vm.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthViewModel>.value(value: auth),
            ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
          ],
          child: MaterialApp(
            home: ProductDetailView(
              productId: 'prod-org-1',
              producerLocation: Future.value(null),
              producerAvatar: Future.value(null),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Oferta de aprovechamiento orgánico'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Recomendaciones de aprovechamiento'),
        200,
      );
      await tester.pumpAndSettle();
      expect(find.text('Recomendaciones de aprovechamiento'), findsOneWidget);
      expect(find.text('Compostaje en hileras'), findsOneWidget);
      expect(
        rpcCalls.where(
          (name) => name.contains('organico') || name.contains('organicas'),
        ),
        isEmpty,
      );

      // Comprar con flag apagado no muestra pestaña Aprovechamiento orgánico.
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthViewModel>.value(value: auth),
            ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
          ],
          child: const MaterialApp(home: ProductsCatalogView()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('buy-catalog-mode')), findsNothing);
    },
  );

  group('ORG-05 Grupo B — Gestión del productor y conciliación histórica', () {
    testWidgets(
      'muestra privado, ofrece con confirmación, retira, reactiva y bloquea doble pulsación',
      (tester) async {
        tester.view.physicalSize = const Size(420, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final product = _organicProduct();
        var active = false;
        var revision = 0;
        Completer<void>? pendingOffer;
        var offerCalls = 0;

        final client = await makeClient(
          tester,
          MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/usuarios')) {
              return http.Response(
                jsonEncode({
                  'id_usuario': 'producer-1',
                  'tipos_usuario': {'nombre_tipo': 'producer'},
                }),
                200,
                request: request,
              );
            }
            if (path.endsWith('/productos')) {
              final singleRow = {
                'id_producto': product.id,
                'id_productor': product.producerId,
                'id_categoria': product.categoryId,
                'id_fase_actual': product.phaseId,
                'nombre_producto': product.name,
                'cantidad_disponible': product.availableQuantity,
                'precio_unitario': product.unitPrice,
                'unidad_medida': 'kg',
                'estado_publicacion': false,
                'categoria': {'nombre_categoria': 'Hortalizas'},
                'fase': {'nombre_fase': 'Aprovechamiento orgánico'},
                'fotografias_producto': <Object?>[],
              };
              return http.Response(
                jsonEncode(
                  request.url.queryParameters.containsKey('id_producto')
                      ? singleRow
                      : [singleRow],
                ),
                200,
                request: request,
              );
            }
            if (path.endsWith('/alternativas_aprovechamiento')) {
              return http.Response(
                jsonEncode([
                  {
                    'titulo_recomendacion': 'Bioabono aeróbico',
                    'descripcion_proceso': 'Mezclar con rastrojo seco.',
                    'id_categoria': 1,
                  },
                ]),
                200,
                request: request,
              );
            }
            if (path.endsWith(
              '/rpc/agro_consultar_mi_disponibilidad_organica',
            )) {
              return http.Response(
                jsonEncode({
                  'id_producto': product.id,
                  'unidad': 'kg',
                  'disponible': 5,
                  'registrada': 5,
                  'origen': 'destino_organico',
                  'id_movimiento': 11,
                  'motivo': null,
                  'revision': revision,
                  'activa': active,
                  'visible': active,
                }),
                200,
                request: request,
              );
            }
            if (path.endsWith('/rpc/agro_ofrecer_organico')) {
              offerCalls++;
              if (pendingOffer case final waiter?) {
                await waiter.future;
              }
              active = true;
              revision++;
              return http.Response(
                jsonEncode({
                  'id_producto': product.id,
                  'unidad': 'kg',
                  'disponible': 5,
                  'registrada': 5,
                  'origen': 'destino_organico',
                  'id_movimiento': 11,
                  'motivo': null,
                  'revision': revision,
                  'activa': true,
                  'visible': true,
                }),
                200,
                request: request,
              );
            }
            if (path.endsWith('/rpc/agro_retirar_oferta_organica')) {
              active = false;
              revision++;
              return http.Response(
                jsonEncode({
                  'id_producto': product.id,
                  'unidad': 'kg',
                  'disponible': 5,
                  'registrada': 5,
                  'origen': 'destino_organico',
                  'id_movimiento': 11,
                  'motivo': null,
                  'revision': revision,
                  'activa': false,
                  'visible': false,
                }),
                200,
                request: request,
              );
            }
            return http.Response('[]', 200, request: request);
          }),
        );

        final supabase = _TestSupabase(client, userId: 'producer-1');
        final auth = _TestAuth(
          supabase,
          role: UserRole.producer,
          uid: 'producer-1',
        );
        final storage = _MemoryStorage();
        final orgRepo = OrganicOffersRepository(
          supabaseService: supabase,
          service: OrganicOffersService(supabase, enabledOverride: true),
          storage: storage,
          enabledOverride: true,
        );
        final vm = ProductsViewModel(
          productsRepository: ProductsRepository(supabaseService: supabase),
          organicEnabled: true,
          organicOffersRepository: orgRepo,
        );
        await tester.runAsync(() => vm.loadCategories());
        addTearDown(() {
          auth.dispose();
          vm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
            ],
            child: MaterialApp(
              home: ProductDetailView(
                productId: 'prod-org-1',
                organicEnabled: true,
                producerLocation: Future.value(null),
                producerAvatar: Future.value(null),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Oferta de aprovechamiento orgánico'),
          200,
        );
        await tester.pumpAndSettle();

        expect(find.text('Privada (sin oferta activa)'), findsOneWidget);
        expect(find.text('Fuera del catálogo comercial'), findsOneWidget);
        expect(find.textContaining('5 kg'), findsWidgets);
        await tester.scrollUntilVisible(find.text('Ofrecer producto'), 120);
        expect(find.text('Ofrecer producto'), findsOneWidget);

        // Bloquea pulsaciones duplicadas mientras la operación está en vuelo.
        final offerCompleter = Completer<void>();
        pendingOffer = offerCompleter;
        await tester.ensureVisible(find.text('Ofrecer producto'));
        await tester.tap(find.text('Ofrecer producto'));
        await tester.pumpAndSettle();
        // Diálogo de confirmación explícita.
        expect(
          find.text('Ofrecer en aprovechamiento orgánico'),
          findsOneWidget,
        );
        await tester.tap(
          find.widgetWithText(FilledButton, 'Ofrecer producto').last,
        );
        await tester.pump();

        expect(offerCalls, 1);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        // Al pulsar de nuevo mientras está cargando/enviando, el botón sigue deshabilitado.
        final offerBtn = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Ofrecer producto').first,
        );
        expect(offerBtn.onPressed, isNull);

        offerCompleter.complete();
        await tester.pumpAndSettle();

        expect(find.text('Oferta orgánica activa'), findsOneWidget);
        expect(find.text('Retirar oferta'), findsOneWidget);

        // Retirar oferta con confirmación explícita.
        await tester.ensureVisible(find.text('Retirar oferta'));
        await tester.tap(find.text('Retirar oferta'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Retirar oferta').last,
        );
        await tester.pumpAndSettle();

        expect(find.text('Privada (sin oferta activa)'), findsOneWidget);
        expect(find.text('Reactivar oferta'), findsOneWidget);

        await tester.scrollUntilVisible(find.text('Bioabono aeróbico'), 200);
        expect(find.text('Bioabono aeróbico'), findsOneWidget);
      },
    );

    testWidgets(
      'concilia lote histórico sin asumir saldo comercial y recarga ante conflicto de revisión 40001',
      (tester) async {
        tester.view.physicalSize = const Size(420, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final product = _organicProduct(
          id: 'prod-hist',
          name: 'Cosecha histórica',
          quantity: 5,
          unit: ProductUnit.lb,
        );
        var reconciled = false;
        double? confirmedAmount;
        var currentRevision = 0;
        var firstOfferAttempt = true;

        final client = await makeClient(
          tester,
          MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/usuarios')) {
              return http.Response(
                jsonEncode({
                  'id_usuario': 'producer-1',
                  'tipos_usuario': {'nombre_tipo': 'producer'},
                }),
                200,
                request: request,
              );
            }
            if (path.endsWith('/productos')) {
              final singleRow = {
                'id_producto': product.id,
                'id_productor': product.producerId,
                'id_categoria': product.categoryId,
                'id_fase_actual': product.phaseId,
                'nombre_producto': product.name,
                'cantidad_disponible': 5,
                'precio_unitario': 3.5,
                'unidad_medida': 'lb',
                'estado_publicacion': false,
                'categoria': {'nombre_categoria': 'Hortalizas'},
                'fase': {'nombre_fase': 'Aprovechamiento orgánico'},
                'fotografias_producto': <Object?>[],
              };
              return http.Response(
                jsonEncode(
                  request.url.queryParameters.containsKey('id_producto')
                      ? singleRow
                      : [singleRow],
                ),
                200,
                request: request,
              );
            }
            if (path.endsWith('/alternativas_aprovechamiento')) {
              return http.Response('[]', 200, request: request);
            }
            if (path.endsWith(
              '/rpc/agro_consultar_mi_disponibilidad_organica',
            )) {
              return http.Response(
                jsonEncode({
                  'id_producto': product.id,
                  'unidad': 'lb',
                  'disponible': reconciled ? confirmedAmount : null,
                  'registrada': 5,
                  'origen': reconciled ? 'conciliacion' : null,
                  'id_movimiento': null,
                  'motivo': reconciled ? null : 'requiere_conciliacion',
                  'revision': currentRevision,
                  'activa': false,
                  'visible': false,
                }),
                200,
                request: request,
              );
            }
            if (path.endsWith('/rpc/agro_conciliar_organico_historico')) {
              final params = jsonDecode(request.body) as Map<String, dynamic>;
              expect(params['p_cantidad'], 3.25);
              reconciled = true;
              confirmedAmount = 3.25;
              currentRevision = 1;
              return http.Response(
                jsonEncode({
                  'id_producto': product.id,
                  'unidad': 'lb',
                  'disponible': 3.25,
                  'registrada': 5,
                  'origen': 'conciliacion',
                  'id_movimiento': null,
                  'motivo': null,
                  'revision': currentRevision,
                  'activa': false,
                  'visible': false,
                }),
                200,
                request: request,
              );
            }
            if (path.endsWith('/rpc/agro_ofrecer_organico')) {
              if (firstOfferAttempt) {
                firstOfferAttempt = false;
                currentRevision = 2;
                return http.Response(
                  jsonEncode({
                    'code': '40001',
                    'message': 'Actualizar disponibilidad',
                  }),
                  400,
                  request: request,
                );
              }
              return http.Response(
                jsonEncode({
                  'id_producto': product.id,
                  'unidad': 'lb',
                  'disponible': 3.25,
                  'registrada': 5,
                  'origen': 'conciliacion',
                  'id_movimiento': null,
                  'motivo': null,
                  'revision': 3,
                  'activa': true,
                  'visible': true,
                }),
                200,
                request: request,
              );
            }
            return http.Response('[]', 200, request: request);
          }),
        );

        final supabase = _TestSupabase(client, userId: 'producer-1');
        final auth = _TestAuth(
          supabase,
          role: UserRole.producer,
          uid: 'producer-1',
        );
        final orgRepo = OrganicOffersRepository(
          supabaseService: supabase,
          service: OrganicOffersService(supabase, enabledOverride: true),
          storage: _MemoryStorage(),
          enabledOverride: true,
        );
        final vm = ProductsViewModel(
          productsRepository: ProductsRepository(supabaseService: supabase),
          organicEnabled: true,
          organicOffersRepository: orgRepo,
        );
        await tester.runAsync(() => vm.loadCategories());
        addTearDown(() {
          auth.dispose();
          vm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
            ],
            child: MaterialApp(
              home: ProductDetailView(
                productId: 'prod-hist',
                organicEnabled: true,
                producerLocation: Future.value(null),
                producerAvatar: Future.value(null),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Oferta de aprovechamiento orgánico'),
          200,
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Disponibilidad orgánica acreditada: Sin acreditar'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text('Registrar cantidad orgánica real'),
          120,
        );
        expect(find.text('Registrar cantidad orgánica real'), findsOneWidget);
        expect(find.text('Ofrecer producto'), findsNothing);

        await tester.ensureVisible(
          find.text('Registrar cantidad orgánica real'),
        );
        await tester.tap(find.text('Registrar cantidad orgánica real'));
        await tester.pumpAndSettle();

        // Validar rechazo de exceso (>5) y aceptación de 3.25.
        await tester.enterText(find.byType(TextFormField), '7');
        await tester.tap(find.text('Confirmar existencia'));
        await tester.pump();
        expect(find.textContaining('Debe estar entre 0 y 5'), findsOneWidget);

        await tester.enterText(find.byType(TextFormField), '3.25');
        await tester.tap(find.text('Confirmar existencia'));
        await tester.pumpAndSettle();

        // Sigue privada tras conciliar, pero ya acreditada con 3,25 libras.
        expect(reconciled, isTrue);
        await tester.scrollUntilVisible(
          find.text('Privada (sin oferta activa)'),
          -120,
        );
        expect(find.text('Privada (sin oferta activa)'), findsOneWidget);
        expect(find.textContaining('3,25 libras'), findsOneWidget);
        await tester.ensureVisible(find.text('Ofrecer producto'));
        expect(find.text('Ofrecer producto'), findsOneWidget);

        // Primer intento recibe 40001 -> informa conflicto y recarga revisión 2.
        await tester.tap(find.text('Ofrecer producto'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Ofrecer producto').last,
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('La disponibilidad del lote cambió'),
          findsOneWidget,
        );
        expect(find.text('Privada (sin oferta activa)'), findsOneWidget);
      },
    );

    testWidgets(
      'Mis publicaciones muestra estado orgánico y motivos de indisponibilidad sin operaciones comerciales',
      (tester) async {
        tester.view.physicalSize = const Size(420, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final product = _organicProduct(
          id: 'prod-comp',
          name: 'Lote con reserva',
          quantity: 8,
          unit: ProductUnit.kg,
        );
        final client = await makeClient(
          tester,
          MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/usuarios')) {
              return http.Response(
                jsonEncode({
                  'id_usuario': 'producer-1',
                  'tipos_usuario': {'nombre_tipo': 'producer'},
                }),
                200,
                request: request,
              );
            }
            if (path.endsWith('/productos')) {
              final row = {
                'id_producto': product.id,
                'id_productor': product.producerId,
                'id_categoria': product.categoryId,
                'id_fase_actual': product.phaseId,
                'nombre_producto': product.name,
                'cantidad_disponible': 8,
                'precio_unitario': 9.5,
                'unidad_medida': 'kg',
                'estado_publicacion': false,
                'categoria': {'nombre_categoria': 'Hortalizas'},
                'fase': {'nombre_fase': 'Aprovechamiento orgánico'},
                'fotografias_producto': <Object?>[],
              };
              return http.Response(
                jsonEncode(
                  request.url.queryParameters.containsKey('id_producto')
                      ? row
                      : [row],
                ),
                200,
                request: request,
              );
            }
            if (path.endsWith(
              '/rpc/agro_consultar_mi_disponibilidad_organica',
            )) {
              return http.Response(
                jsonEncode({
                  'id_producto': product.id,
                  'unidad': 'kg',
                  'disponible': 8,
                  'registrada': 8,
                  'origen': 'destino_organico',
                  'id_movimiento': 20,
                  'motivo': 'compromisos',
                  'revision': 0,
                  'activa': false,
                  'visible': false,
                }),
                200,
                request: request,
              );
            }
            return http.Response('[]', 200, request: request);
          }),
        );

        final supabase = _TestSupabase(client, userId: 'producer-1');
        final auth = _TestAuth(
          supabase,
          role: UserRole.producer,
          uid: 'producer-1',
        );
        final orgRepo = OrganicOffersRepository(
          supabaseService: supabase,
          service: OrganicOffersService(supabase, enabledOverride: true),
          storage: _MemoryStorage(),
          enabledOverride: true,
        );
        final vm = ProductsViewModel(
          productsRepository: ProductsRepository(supabaseService: supabase),
          organicEnabled: true,
          organicOffersRepository: orgRepo,
        );
        await tester.runAsync(() => vm.loadCategories());
        addTearDown(() {
          auth.dispose();
          vm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
            ],
            child: const MaterialApp(
              home: ProductsCatalogView(
                initialMine: true,
                organicEnabled: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Lote con reserva'), findsOneWidget);
        expect(
          find.textContaining('Disponible orgánico: 8 kg'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Existen pedidos o reservas abiertos'),
          findsOneWidget,
        );
        expect(find.textContaining('\$'), findsNothing);

        // Abre gestión orgánica desde el menú de Mis publicaciones y verifica bloqueo de oferta.
        await tester.tap(find.byTooltip('Más acciones para Lote con reserva'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Gestionar oferta orgánica'));
        await tester.pumpAndSettle();

        expect(find.text('Oferta de aprovechamiento orgánico'), findsOneWidget);
        expect(find.text('Ofrecer producto'), findsNothing);
        expect(find.text('Ver recomendaciones'), findsOneWidget);
      },
    );
  });

  group('ORG-05 Grupo B — Catálogo público en Comprar y consulta Grupo C', () {
    testWidgets(
      'permite navegar a comprador y otro productor, oculta precios/datos privados, pagina, maneja errores y habilita Consultar por chat',
      (tester) async {
        final listedCalls = <String?>[];
        var returnError = false;
        var emptyCatalog = false;

        final page1 = List.generate(
          20,
          (i) => {
            'id_producto': 'org-${i.toString().padLeft(2, '0')}',
            'nombre': i == 0 ? 'Compost de banano' : 'Lote orgánico $i',
            'fotografia': null,
            'cantidad': 10 + i,
            'unidad': 'kg',
            'zona': i == 0 ? 'Ambato, Tungurahua' : 'Quito, Pichincha',
            'precio_unitario': 99.99,
          },
        );
        final page2 = [
          {
            'id_producto': 'org-20',
            'nombre': 'Pulpa orgánica',
            'fotografia': null,
            'cantidad': 4,
            'unidad': 'lb',
            'zona': 'Cuenca, Azuay',
          },
        ];

        final client = await makeClient(
          tester,
          MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/rpc/agro_listar_productos_catalogo')) {
              return http.Response('[]', 200, request: request);
            }
            if (path.endsWith('/rpc/agro_listar_ofertas_organicas')) {
              final params = jsonDecode(request.body) as Map<String, dynamic>;
              final after = params['p_despues'] as String?;
              listedCalls.add(after);
              if (returnError) {
                return http.Response(
                  jsonEncode({'code': 'PGRST202', 'message': 'missing rpc'}),
                  404,
                  request: request,
                );
              }
              if (emptyCatalog) {
                return http.Response('[]', 200, request: request);
              }
              return http.Response(
                jsonEncode(after == null ? page1 : page2),
                200,
                request: request,
              );
            }
            return http.Response('[]', 200, request: request);
          }),
        );

        final supabase = _TestSupabase(client, userId: 'buyer-1');
        final auth = _TestAuth(supabase, role: UserRole.buyer, uid: 'buyer-1');
        final orgRepo = OrganicOffersRepository(
          supabaseService: supabase,
          service: OrganicOffersService(supabase, enabledOverride: true),
          storage: _MemoryStorage(),
          enabledOverride: true,
        );
        final vm = ProductsViewModel(
          productsRepository: ProductsRepository(supabaseService: supabase),
          organicEnabled: true,
          organicOffersRepository: orgRepo,
        );
        await tester.runAsync(() => vm.loadCategories());
        addTearDown(() {
          auth.dispose();
          vm.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
            ],
            child: const MaterialApp(
              home: ProductsCatalogView(organicEnabled: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('buy-catalog-mode')), findsOneWidget);
        await tester.tap(find.text('Aprovechamiento orgánico'));
        await tester.pumpAndSettle();

        expect(find.text('Compost de banano'), findsOneWidget);
        expect(find.text('Disponible: 10 kg'), findsOneWidget);
        expect(find.text('Zona: Ambato, Tungurahua'), findsOneWidget);
        // Nunca muestra precios ni botón activo de consulta comercial.
        expect(find.textContaining('99.99'), findsNothing);
        expect(find.textContaining('\$'), findsNothing);

        final consultButtons = tester
            .widgetList<OrganicChatConsultButton>(
              find.byType(OrganicChatConsultButton),
            )
            .toList();
        expect(consultButtons, isNotEmpty);
        for (final button in consultButtons) {
          expect(button.onPressed, isNotNull);
        }

        // Búsqueda local advierte si aún hay páginas por cargar.
        await tester.enterText(find.byType(TextField), 'Pulpa');
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Filtro local sobre 20 ofertas cargadas'),
          findsOneWidget,
        );

        // Cargar segunda página con cursor p_despues y encontrar Pulpa orgánica.
        await tester.tap(find.text('Cargar más'));
        await tester.pumpAndSettle();
        expect(listedCalls, [null, 'org-19']);
        expect(find.text('Pulpa orgánica'), findsOneWidget);
        expect(find.text('Disponible: 4 libras'), findsOneWidget);
        expect(find.text('Zona: Cuenca, Azuay'), findsOneWidget);

        // Verificar que ningún botón de chat orgánico invocó consulta orgánica.
        expect(listedCalls.length, 2);

        // Productor también puede consultar en Comprar -> Aprovechamiento orgánico, sin sus propios lotes.
        auth.role = UserRole.producer;
        auth.uid = 'producer-2';
        supabase.userId = 'producer-2';
        await tester.runAsync(() => vm.loadCategories());
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
            ],
            child: const MaterialApp(
              home: ProductsCatalogView(
                key: ValueKey('producer-organic-catalog'),
                organicEnabled: true,
                initialOrganic: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('buy-catalog-mode')), findsOneWidget);
        expect(find.text('Compost de banano'), findsOneWidget);

        // Estado vacío y error con reintento.
        emptyCatalog = true;
        await tester.tap(find.byTooltip('Actualizar catalogo'));
        await tester.pumpAndSettle();
        expect(
          find.text('Aún no hay ofertas orgánicas disponibles'),
          findsOneWidget,
        );

        emptyCatalog = false;
        returnError = true;
        await tester.tap(find.byTooltip('Actualizar catalogo'));
        await tester.pumpAndSettle();
        expect(
          find.text('No se pudieron cargar las ofertas orgánicas'),
          findsOneWidget,
        );
        expect(find.text('Reintentar'), findsOneWidget);
        await tester.pump(const Duration(seconds: 13));
        await tester.pumpAndSettle();
      },
    );
  });
}
