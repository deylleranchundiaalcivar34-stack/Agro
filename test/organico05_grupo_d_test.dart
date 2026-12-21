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
import 'package:proyecto_agro/features/chat/data/models/consultation_context.dart';
import 'package:proyecto_agro/features/chat/data/models/contact_request.dart';
import 'package:proyecto_agro/features/chat/data/models/unified_chat.dart';
import 'package:proyecto_agro/features/chat/data/repositories/chat_repository.dart';
import 'package:proyecto_agro/features/chat/data/repositories/contact_requests_repository.dart';
import 'package:proyecto_agro/features/chat/presentation/views/chat_room_view.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/organic_consultation_form_sheet.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/organic_offer.dart';
import 'package:proyecto_agro/features/products/data/models/phase_proposal.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/organic_offers_repository.dart';
import 'package:proyecto_agro/features/products/data/repositories/phase_repository.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/data/services/organic_offers_service.dart';
import 'package:proyecto_agro/features/products/data/services/phase_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/phase_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_detail_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/products_catalog_view.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/organic_offer_management_panel.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/organic_recommendations.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_commercial_indicators_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response _json(Object? body, http.Request request, {int status = 200}) =>
    http.Response(
      jsonEncode(body),
      status,
      request: request,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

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
  String id = 'prod-org-d1',
  String producerId = 'producer-1',
  String name = 'Compost maduro de banano',
  bool published = false,
}) => AgriculturalProduct(
  id: id,
  producerId: producerId,
  categoryId: 1,
  phaseId: 4,
  name: name,
  availableQuantity: 10,
  unitPrice: 4.5,
  isPublished: published,
  categoryName: 'Frutas',
  phaseName: 'Aprovechamiento orgánico',
  unit: ProductUnit.kg,
  estimatedHarvestDate: DateTime.utc(2026, 12, 1),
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

  group('ORG-05 Grupo D — Controles por defecto y matriz de 4 combinaciones', () {
    test('ambos feature flags permanecen desactivados por defecto', () {
      expect(organicOffersEnabled, isFalse);
      expect(agriculturalTypesEnabled, isFalse);
    });

    for (final combo in [
      (types: false, organic: false),
      (types: true, organic: false),
      (types: false, organic: true),
      (types: true, organic: true),
    ]) {
      testWidgets(
        'ProductDetailView y ProductsCatalogView respetan (types=${combo.types}, organic=${combo.organic}) de forma independiente',
        (tester) async {
          final rpcCalls = <String>[];
          final product = _organicProduct();
          final client = await makeClient(
            tester,
            MockClient((request) async {
              final path = request.url.path;
              if (path.contains('/rpc/')) {
                final fn = path.split('/rpc/').last;
                rpcCalls.add(fn);
                if (fn == 'agro_consultar_mi_disponibilidad_organica') {
                  return _json({
                    'id_producto': product.id,
                    'unidad': 'kg',
                    'registrada': 10,
                    'disponible': 8,
                    'origen': 'destino_organico',
                    'motivo': null,
                    'revision': 2,
                    'activa': true,
                    'visible': true,
                  }, request);
                }
                if (fn == 'agro_consultar_periodo_publicacion') {
                  return _json({
                    'id_producto': product.id,
                    'fase': 'Aprovechamiento orgánico',
                    'hoy': '2026-12-18',
                    'id_historial': '8c1f0000-0000-0000-0000-000000000101',
                    'ingreso': '2026-12-10',
                    'origen': 'no_aplica',
                    'fecha_estimada_cosecha': '2026-12-01',
                    'fecha_real_cosecha': '2026-12-03',
                    'revision_cosecha': 1,
                    'dias_desde_cosecha': 15,
                    'bloqueos': <String>[],
                    'es_candidato': false,
                  }, request);
                }
                if (fn == 'agro_contar_notificaciones_fase') {
                  return _json({'no_leidas': 0, 'pendientes': 0}, request);
                }
                if (fn == 'agro_listar_mis_propuestas_fase') {
                  return _json(<Object?>[], request);
                }
                if (fn == 'agro_listar_ofertas_organicas') {
                  return _json([
                    {
                      'id_producto': 'other-org-1',
                      'nombre': 'Bagazo de caña',
                      'fotografia': null,
                      'cantidad': 12,
                      'unidad': 'kg',
                      'zona': 'Ambato, Tungurahua',
                    },
                  ], request);
                }
                return _json(<Object?>[], request);
              }
              if (path.endsWith('/rest/v1/productos')) {
                final row = {
                  'id_producto': product.id,
                  'id_productor': product.producerId,
                  'id_categoria': 1,
                  'id_fase_actual': 4,
                  'nombre_producto': product.name,
                  'cantidad_disponible': 10,
                  'precio_unitario': 4.5,
                  'unidad_medida': 'kg',
                  'estado_publicacion': false,
                  'categoria': {'nombre_categoria': 'Frutas'},
                  'fase': {'nombre_fase': 'Aprovechamiento orgánico'},
                  'fotografias_producto': <Object?>[],
                };
                final isSingle =
                    request.headers['Accept']?.contains(
                      'application/vnd.pgrst.object+json',
                    ) ==
                    true;
                return _json(isSingle ? row : [row], request);
              }
              if (path.endsWith('/rest/v1/categorias_agricolas')) {
                return _json([
                  {'id_categoria': 1, 'nombre_categoria': 'Frutas'},
                ], request);
              }
              if (path.endsWith('/rest/v1/usuarios')) {
                return _json({
                  'id_usuario': 'producer-1',
                  'tipos_usuario': {'nombre_tipo': 'producer'},
                }, request);
              }
              if (path.endsWith('/rest/v1/alternativas_aprovechamiento')) {
                return _json([
                  {
                    'id_alternativa': 'alt-1',
                    'titulo': 'Compostaje en hileras',
                    'descripcion': 'Airear cada 7 días.',
                    'id_categoria': 1,
                  },
                ], request);
              }
              return _json(<Map<String, dynamic>>[], request);
            }),
          );

          tester.view.physicalSize = const Size(1000, 2600);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final supabase = _TestSupabase(client, userId: 'producer-1');
          final auth = _TestAuth(
            supabase,
            role: UserRole.producer,
            uid: 'producer-1',
          );
          final vm = ProductsViewModel(
            productsRepository: ProductsRepository(supabaseService: supabase),
            organicOffersRepository: OrganicOffersRepository(
              supabaseService: supabase,
              service: OrganicOffersService(
                supabase,
                enabledOverride: combo.organic,
              ),
              storage: _MemoryStorage(),
              enabledOverride: combo.organic,
            ),
            organicEnabled: combo.organic,
          );
          final phaseVm = PhaseViewModel(
            PhaseRepository(PhaseService(supabase)),
          )..setAccount('producer-1');
          await tester.runAsync(() => vm.loadCategories());
          addTearDown(() {
            auth.dispose();
            vm.dispose();
            phaseVm.dispose();
          });

          // 1) ProductDetailView propio en Aprovechamiento orgánico.
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthViewModel>.value(value: auth),
                ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
                ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
              ],
              child: MaterialApp(
                home: ProductDetailView(
                  productId: product.id,
                  typesEnabled: combo.types,
                  organicEnabled: combo.organic,
                  producerLocation: Future.value(null),
                  producerAvatar: Future.value(null),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Recomendaciones orgánicas siempre conservadas y publicación fuera del catálogo de ventas.
          expect(find.byType(OrganicRecommendations), findsOneWidget);
          expect(find.text('Fuera del catálogo de ventas.'), findsOneWidget);

          if (combo.organic) {
            expect(find.byType(OrganicOfferManagementPanel), findsOneWidget);
            expect(
              rpcCalls,
              contains('agro_consultar_mi_disponibilidad_organica'),
            );
          } else {
            expect(find.byType(OrganicOfferManagementPanel), findsNothing);
            expect(
              rpcCalls,
              isNot(contains('agro_consultar_mi_disponibilidad_organica')),
            );
          }

          if (combo.types) {
            expect(
              find.byType(ProductCommercialIndicatorsCard),
              findsOneWidget,
            );
            expect(rpcCalls, contains('agro_consultar_periodo_publicacion'));
            // En aprovechamiento orgánico nunca hay contador comercial activo de venta.
            expect(
              find.text(
                'En Aprovechamiento orgánico: sin contador comercial de venta.',
              ),
              findsOneWidget,
            );
            // Cosecha real conservada de manera independiente.
            expect(find.textContaining('15 días'), findsOneWidget);
          } else {
            expect(find.byType(ProductCommercialIndicatorsCard), findsNothing);
            expect(
              rpcCalls,
              isNot(contains('agro_consultar_periodo_publicacion')),
            );
          }

          // 2) ProductsCatalogView (Comprar) bajo la misma combinación.
          rpcCalls.clear();
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthViewModel>.value(value: auth),
                ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
                ChangeNotifierProvider<PhaseViewModel>.value(value: phaseVm),
              ],
              child: MaterialApp(
                home: ProductsCatalogView(
                  typesEnabled: combo.types,
                  organicEnabled: combo.organic,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          if (combo.organic) {
            expect(find.byKey(const Key('buy-catalog-mode')), findsOneWidget);
          } else {
            expect(find.byKey(const Key('buy-catalog-mode')), findsNothing);
            expect(rpcCalls, isNot(contains('agro_listar_ofertas_organicas')));
          }
          // El lote orgánico propio nunca aparece en catálogo comercial de Comprar.
          expect(find.text(product.name), findsNothing);
        },
      );
    }
  });

  group('ORG-05 Grupo D — Flujo integral orgánico, degradación RPC y compatibilidad', () {
    testWidgets(
      'conciliación, oferta, consulta por chat, aceptación, mensajería, retiro, conservación de historial y nuevo ciclo sin tocar RPC comerciales',
      (tester) async {
        final calls = <String>[];
        var cycle = 1;
        var activeOffer = false;
        // El control remoto puede apagarse sin retirar la oferta ni cerrar la sala.
        var org03Enabled = true;
        var reconciled = false;
        var status = 'pendiente';
        var chatEnabled = false;
        String? requestId;
        final sentChatMessages = <String>[];
        final messages = <Map<String, dynamic>>[];

        final client = await makeClient(
          tester,
          MockClient((request) async {
            final path = request.url.path;
            final query = request.url.queryParameters;
            if (path.contains('/rpc/')) {
              final fn = path.split('/rpc/').last;
              calls.add(fn);
              if (fn == 'agro_consultar_mi_disponibilidad_organica') {
                return _json({
                  'id_producto': 'prod-hist-1',
                  'unidad': 'lb',
                  'registrada': 5,
                  'disponible': reconciled ? 3.5 : null,
                  'origen': reconciled ? 'conciliacion' : null,
                  'motivo': reconciled ? null : 'requiere_conciliacion',
                  'revision': reconciled
                      ? (activeOffer ? 2 : (cycle > 1 ? 3 : 1))
                      : 0,
                  'activa': activeOffer,
                  'visible': reconciled && activeOffer,
                }, request);
              }
              if (fn == 'agro_conciliar_organico_historico') {
                reconciled = true;
                return _json({
                  'id_producto': 'prod-hist-1',
                  'unidad': 'lb',
                  'registrada': 5,
                  'disponible': 3.5,
                  'origen': 'conciliacion',
                  'motivo': null,
                  'revision': 1,
                  'activa': false,
                  'visible': false,
                }, request);
              }
              if (fn == 'agro_ofrecer_organico') {
                activeOffer = true;
                return _json({
                  'id_producto': 'prod-hist-1',
                  'unidad': 'lb',
                  'registrada': 5,
                  'disponible': 3.5,
                  'origen': 'conciliacion',
                  'motivo': null,
                  'revision': 2,
                  'activa': true,
                  'visible': true,
                }, request);
              }
              if (fn == 'agro_retirar_oferta_organica') {
                activeOffer = false;
                cycle++;
                return _json({
                  'id_producto': 'prod-hist-1',
                  'unidad': 'lb',
                  'registrada': 5,
                  'disponible': 3.5,
                  'origen': 'conciliacion',
                  'motivo': null,
                  'revision': 3,
                  'activa': false,
                  'visible': false,
                }, request);
              }
              if (fn == 'agro_listar_ofertas_organicas') {
                return _json(
                  activeOffer
                      ? [
                          {
                            'id_producto': 'prod-hist-1',
                            'nombre': 'Banano maduro histórico',
                            'fotografia': null,
                            'cantidad': 3.5,
                            'unidad': 'lb',
                            'zona': 'Machala, El Oro',
                          },
                        ]
                      : <Object?>[],
                  request,
                );
              }
              if (fn == 'agro_consultar_oferta_organica') {
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                requestId = body['p_solicitud'] as String;
                return _json('conv-e2e-1', request);
              }
              if (fn == 'chat03_responder_solicitud') {
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                if (body['p_aceptar'] == true) {
                  status = 'aceptada';
                  chatEnabled = true;
                } else {
                  status = 'rechazada';
                }
                return _json('conv-e2e-1', request);
              }
              if (fn == 'agro_contexto_consulta') {
                final available = org03Enabled && activeOffer && cycle == 1;
                return _json({
                  'id_solicitud': requestId,
                  'id_conversacion': 'conv-e2e-1',
                  'id_producto': 'prod-hist-1',
                  'contexto': 'organico',
                  'ciclo_organico': 1,
                  'estado_solicitud': status,
                  'producto_nombre': 'Banano maduro histórico',
                  'unidad': 'lb',
                  'cantidad_solicitada': 2,
                  'oferta_disponible': available,
                  'disponible_organico': available ? 3.5 : null,
                  'puede_escribir': chatEnabled,
                  'permite_operaciones_comerciales': false,
                  'permite_entrega_organica': status == 'aceptada' && available,
                }, request);
              }
              if (fn == 'chat04_marcar_lectura') {
                return _json(null, request);
              }
            }
            if (path.endsWith('/rest/v1/chat03_tarjetas_solicitud')) {
              final card = {
                'id_solicitud': requestId ?? 'sol-e2e-1',
                'id_conversacion': 'conv-e2e-1',
                'id_producto': 'prod-hist-1',
                'id_comprador': 'buyer-1',
                'id_destinatario': 'producer-1',
                'producto_nombre_contacto': 'Banano maduro histórico',
                'unidad_contacto': 'lb',
                'cantidad_solicitada': 2,
                'mensaje_inicial': 'Hola, solicito 2 lb para compost.',
                'estado_solicitud': status,
                'contexto': 'organico',
                'ciclo_organico': 1,
                'created_at': '2026-12-18T14:00:00Z',
              };
              final isSingle =
                  request.headers['Accept']?.contains(
                    'application/vnd.pgrst.object+json',
                  ) ==
                  true;
              return _json(isSingle ? card : [card], request);
            }
            if (path.endsWith('/rest/v1/conversaciones_privadas')) {
              if (query['select'] == 'habilitada_en') {
                return _json({
                  'habilitada_en': chatEnabled ? '2026-12-18T14:05:00Z' : null,
                }, request);
              }
              return _json({
                'id_conversacion': 'conv-e2e-1',
                'usuario_menor': 'buyer-1',
                'usuario_mayor': 'producer-1',
                'creada_en': '2026-12-18T14:00:00Z',
                'habilitada_en': chatEnabled ? '2026-12-18T14:05:00Z' : null,
                'conversaciones_chats_historicos': <Object?>[],
              }, request);
            }
            if (path.endsWith('/rest/v1/mensajes')) {
              if (request.method == 'POST') {
                final payload =
                    jsonDecode(request.body) as Map<String, dynamic>;
                sentChatMessages.add(payload['contenido'] as String);
                final row = {
                  'id_mensaje': 'msg-e2e-${messages.length + 1}',
                  'id_conversacion': 'conv-e2e-1',
                  'id_remitente': 'producer-1',
                  'contenido': payload['contenido'],
                  'fecha_hora_envio': '2026-12-18T14:10:00Z',
                  'tipo_contenido': 'texto',
                };
                messages.add(row);
                return _json(row, request, status: 201);
              }
              return _json(messages, request);
            }
            if (path.endsWith('/rest/v1/chat04_lecturas')) {
              return _json(<Map<String, dynamic>>[], request);
            }
            return _json(<Map<String, dynamic>>[], request);
          }),
        );

        // 1) Titular concilia y ofrece el lote histórico.
        final prodSupabase = _TestSupabase(client, userId: 'producer-1');
        final orgRepo = OrganicOffersRepository(
          supabaseService: prodSupabase,
          service: OrganicOffersService(prodSupabase, enabledOverride: true),
          storage: _MemoryStorage(),
          enabledOverride: true,
        );
        final initialAvail = await orgRepo.readMyAvailability('prod-hist-1');
        expect(initialAvail!.requiresReconciliation, isTrue);

        final afterReconcile = await orgRepo.reconcileHistorical(
          productId: 'prod-hist-1',
          revision: initialAvail.revision,
          quantity: 3.5,
        );
        expect(afterReconcile.available, 3.5);
        expect(afterReconcile.active, isFalse);

        final afterOffer = await orgRepo.offer(
          productId: 'prod-hist-1',
          revision: afterReconcile.revision,
        );
        expect(afterOffer.active, isTrue);
        expect(afterOffer.visible, isTrue);

        // 2) Comprador lista ofertas y envía consulta desde formulario.
        final buyerSupabase = _TestSupabase(client, userId: 'buyer-1');
        final buyerOrgRepo = OrganicOffersRepository(
          supabaseService: buyerSupabase,
          service: OrganicOffersService(buyerSupabase, enabledOverride: true),
          storage: _MemoryStorage(),
          enabledOverride: true,
        );
        final offers = await buyerOrgRepo.listOffers();
        expect(offers, hasLength(1));
        expect(offers.single.quantity, 3.5);

        final buyerContactRepo = ContactRequestsRepository(
          supabaseService: buyerSupabase,
          storage: _MemoryStorage(),
          organicEnabled: true,
        );
        ContactRequest? created;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OrganicConsultationFormSheet(
                offer: offers.single,
                repository: buyerContactRepo,
                account: 'buyer-1',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Interceptar el resultado mediante repo directo / botón dentro de sheet:
        tester.view.physicalSize = const Size(1000, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    created = await showModalBottomSheet<ContactRequest>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => OrganicConsultationFormSheet(
                        offer: offers.single,
                        repository: buyerContactRepo,
                        account: 'buyer-1',
                      ),
                    );
                  },
                  child: const Text('Consultar'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Consultar'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('organic-consult-quantity')),
          '2',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('organic-consult-submit')));
        await tester.pumpAndSettle();
        expect(created, isNotNull);
        expect(created!.isOrganic, isTrue);

        // 3) Productor acepta en ChatRoomView, intercambia mensajes y retira la oferta.
        final chatRepo = ChatRepository(supabaseService: prodSupabase);
        final prodContactRepo = ContactRequestsRepository(
          supabaseService: prodSupabase,
          storage: _MemoryStorage(),
          organicEnabled: true,
        );
        final changes = StreamController<void>.broadcast();
        addTearDown(changes.close);

        await tester.pumpWidget(
          MaterialApp(
            home: ChatRoomView(
              roomId: 'conv-e2e-1',
              repository: chatRepo,
              requestsRepository: prodContactRepo,
              unifiedChanges: changes.stream,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Aceptar'));
        await tester.pumpAndSettle();
        expect(status, 'aceptada');

        await tester.enterText(find.byType(TextField), 'Retira mañana 9am');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();
        expect(sentChatMessages, ['Retira mañana 9am']);

        // Con ORG-03 apagado el servidor conserva el permiso de escritura del chat aceptado.
        org03Enabled = false;
        changes.add(null);
        await tester.pumpAndSettle();
        expect(activeOffer, isTrue);
        expect(find.text('Oferta ya no disponible'), findsOneWidget);
        expect(find.text('Retira mañana 9am'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).enabled,
          isTrue,
        );
        await tester.enterText(find.byType(TextField), 'Sigo en la sala');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();
        expect(sentChatMessages, ['Retira mañana 9am', 'Sigo en la sala']);
        org03Enabled = true;
        changes.add(null);
        await tester.pumpAndSettle();
        expect(find.text('Oferta ya no disponible'), findsNothing);

        // Retira oferta y vuelve a ofrecer en ciclo 2 -> historial del ciclo 1 permanece legible y con chat activo.
        await orgRepo.withdraw(
          productId: 'prod-hist-1',
          revision: afterOffer.revision,
        );
        changes.add(null);
        await tester.pumpAndSettle();

        expect(find.text('Oferta ya no disponible'), findsOneWidget);
        expect(find.text('Retira mañana 9am'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).enabled,
          isTrue,
        );

        // Confirmar que ninguna RPC comercial ni de entregas fue invocada.
        for (final forbidden in [
          'neg01_operar',
          'neg01_consultar',
          'comp01_operar',
          'agro_registrar_venta_externa',
          'agro_ajustar_inventario_libre',
          'agro_confirmar_pedido',
        ]) {
          expect(calls, isNot(contains(forbidden)));
        }
      },
    );

    test('maneja PGRST202 y 42883 de forma segura cuando ORG-03/ORG-04 aún no están en Supabase y conserva compatibilidad histórica de contextos', () async {
      final client = activeClient = SupabaseClient(
        'https://example.supabase.co',
        'fake-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/rpc/agro_listar_ofertas_organicas')) {
            return _json(
              {'code': 'PGRST202', 'message': 'missing rpc'},
              request,
              status: 404,
            );
          }
          if (request.url.path.endsWith('/rpc/agro_contexto_consulta')) {
            return _json(
              {'code': '42883', 'message': 'undefined_function'},
              request,
              status: 404,
            );
          }
          return _json(<Object?>[], request);
        }),
      );

      final supabase = _TestSupabase(client, userId: 'buyer-1');
      final orgRepo = OrganicOffersRepository(
        supabaseService: supabase,
        service: OrganicOffersService(supabase, enabledOverride: true),
        storage: _MemoryStorage(),
        enabledOverride: true,
      );
      final contactRepo = ContactRequestsRepository(
        supabaseService: supabase,
        storage: _MemoryStorage(),
        organicEnabled: true,
      );

      await expectLater(
        orgRepo.listOffers(),
        throwsA(
          isA<OrganicOfferException>().having(
            (e) => e.isUnavailable,
            'isUnavailable',
            isTrue,
          ),
        ),
      );
      await expectLater(
        contactRepo.readOrganicContext('sol-missing'),
        throwsA(
          isA<OrganicOfferException>().having(
            (e) => e.isUnavailable,
            'isUnavailable',
            isTrue,
          ),
        ),
      );

      // Solicitudes históricas sin columna contexto conservan comportamiento comercial.
      final legacyRequest = ContactRequest.fromMap({
        'id_solicitud': 'sol-legacy-1',
        'id_producto': 'prod-legacy-1',
        'id_comprador': 'buyer-1',
        'cantidad_solicitada': 2,
        'mensaje_inicial': 'Hola',
        'estado_solicitud': 'aceptada',
      });
      expect(legacyRequest.contextType, ConsultationContextType.commercial);
      expect(legacyRequest.allowsCommercialOperations, isTrue);

      // Un valor de contexto desconocido nunca habilita operaciones comerciales ni entregas.
      final unknownUnified = UnifiedChat(
        firstUser: 'buyer-1',
        secondUser: 'producer-1',
        historicalIds: const [],
        canWrite: true,
        hasUnknownContextRequests: true,
      );
      expect(unknownUnified.allowsCommercialOperations, isFalse);
      expect(unknownUnified.isOrganicOnly, isFalse);
    });
  });
}
