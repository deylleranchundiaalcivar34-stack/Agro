import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/chat/data/models/consultation_context.dart';
import 'package:proyecto_agro/features/chat/data/models/contact_request.dart';
import 'package:proyecto_agro/features/chat/data/repositories/chat_repository.dart';
import 'package:proyecto_agro/features/chat/data/repositories/contact_requests_repository.dart';
import 'package:proyecto_agro/features/chat/presentation/views/chat_room_view.dart';
import 'package:proyecto_agro/features/chat/presentation/views/contact_requests_view.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/conversation_request_card.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/organic_consultation_form_sheet.dart';
import 'package:proyecto_agro/features/chat/utils/chat_notification_route.dart';
import 'package:proyecto_agro/features/products/data/models/organic_offer.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/organic_offers_repository.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/data/services/organic_offers_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/products_catalog_view.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/organic_offer_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response _jsonResponse(
  Object? body,
  http.Request request, {
  int status = 200,
}) => http.Response(
  jsonEncode(body),
  status,
  request: request,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

class _TestSupabase extends SupabaseService {
  _TestSupabase(this._client, {this.userId = 'buyer-1'});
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
    this.role = UserRole.buyer,
    this.uid = 'buyer-1',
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

ContactRequest _organicRequest({
  String id = 'sol-org-1',
  String chatId = 'conv-pareja-1',
  String productId = 'prod-org-1',
  String buyerId = 'buyer-1',
  String recipientId = 'producer-1',
  String productName = 'Compost de banano',
  String status = 'pendiente',
  double quantity = 5,
  String unit = 'kg',
  int cycle = 1,
}) => ContactRequest(
  id: id,
  productId: productId,
  buyerId: buyerId,
  recipientId: recipientId,
  productName: productName,
  buyerName: 'María Compradora',
  productUnit: unit,
  quantity: quantity,
  initialMessage: ContactRequest.buildOrganicInitialMessage(
    productName: productName,
    quantity: quantity,
    unit: unit,
  ),
  status: status,
  createdAt: DateTime.utc(2026, 12, 18, 10),
  chatId: chatId,
  isUnified: true,
  contextType: ConsultationContextType.organic,
  rawContext: 'organico',
  organicCycle: cycle,
);

ContactRequest _commercialRequest({
  String id = 'sol-com-1',
  String chatId = 'conv-pareja-1',
  String productId = 'prod-com-1',
  String buyerId = 'buyer-1',
  String recipientId = 'producer-1',
  String productName = 'Tomate riñón',
  String status = 'aceptada',
}) => ContactRequest(
  id: id,
  productId: productId,
  buyerId: buyerId,
  recipientId: recipientId,
  productName: productName,
  buyerName: 'María Compradora',
  productUnit: 'kg',
  quantity: 8,
  initialMessage: ContactRequest.buildInitialMessage(
    productName: productName,
    quantity: 8,
    unit: 'kg',
  ),
  status: status,
  createdAt: DateTime.utc(2026, 12, 18, 9),
  chatId: chatId,
  isUnified: true,
  contextType: ConsultationContextType.commercial,
  rawContext: 'comercial',
);

ContactRequest _unknownRequest({
  String id = 'sol-unk-1',
  String chatId = 'conv-pareja-1',
}) => ContactRequest(
  id: id,
  productId: 'prod-fut-1',
  buyerId: 'buyer-1',
  recipientId: 'producer-1',
  productName: 'Lote experimental',
  buyerName: 'María Compradora',
  productUnit: 'kg',
  quantity: 2,
  initialMessage: 'Consulta especial',
  status: 'aceptada',
  createdAt: DateTime.utc(2026, 12, 18, 11),
  chatId: chatId,
  isUnified: true,
  contextType: ConsultationContextType.unknown,
  rawContext: 'futuro_v2',
);

ConsultationContext _organicContext({
  String requestId = 'sol-org-1',
  String chatId = 'conv-pareja-1',
  String productId = 'prod-org-1',
  String status = 'pendiente',
  bool? offerAvailable = true,
  double? availableOrganic = 12,
  bool canWrite = true,
  int cycle = 1,
  bool allowsDelivery = true,
}) => ConsultationContext(
  requestId: requestId,
  conversationId: chatId,
  productId: productId,
  contextType: ConsultationContextType.organic,
  rawContext: 'organico',
  organicCycle: cycle,
  requestStatus: status,
  productName: 'Compost de banano',
  unit: ProductUnit.kg,
  rawUnit: 'kg',
  requestedQuantity: 5,
  offerAvailable: offerAvailable,
  availableOrganic: availableOrganic,
  canWrite: canWrite,
  allowsCommercialOperations: false,
  allowsOrganicDelivery: allowsDelivery,
);

Map<String, dynamic> _cardRow({
  required String id,
  required String chatId,
  required String productId,
  required String buyerId,
  required String recipientId,
  required String productName,
  required String unit,
  required double quantity,
  required String message,
  required String status,
  required String context,
  int? organicCycle,
  String createdAt = '2026-12-18T10:00:00Z',
}) => {
  'id_solicitud': id,
  'id_conversacion': chatId,
  'id_producto': productId,
  'id_comprador': buyerId,
  'id_destinatario': recipientId,
  'producto_nombre_contacto': productName,
  'unidad_contacto': unit,
  'cantidad_solicitada': quantity,
  'mensaje_inicial': message,
  'estado_solicitud': status,
  'contexto': context,
  'ciclo_organico': organicCycle,
  'created_at': createdAt,
};

Map<String, dynamic> _contextRpcRow({
  required String requestId,
  required String chatId,
  required String productId,
  required String status,
  required bool offerAvailable,
  required double availableOrganic,
  required bool canWrite,
  int cycle = 1,
  bool allowsDelivery = true,
}) => {
  'id_solicitud': requestId,
  'id_conversacion': chatId,
  'id_producto': productId,
  'contexto': 'organico',
  'ciclo_organico': cycle,
  'estado_solicitud': status,
  'producto_nombre': 'Compost de banano',
  'unidad': 'kg',
  'cantidad_solicitada': 5,
  'oferta_disponible': offerAvailable,
  'disponible_organico': availableOrganic,
  'puede_escribir': canWrite,
  'permite_operaciones_comerciales': false,
  'permite_entrega_organica': allowsDelivery,
};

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

  group('ORG-05 Grupo C — Compatibilidad con feature flag desactivado', () {
    testWidgets(
      'flag desactivado oculta catálogo orgánico, no llama RPC orgánicas y bloquea comercio si llega tarjeta orgánica o desconocida',
      (tester) async {
        final rpcCalls = <String>[];
        final client = await makeClient(
          tester,
          MockClient((request) async {
            if (request.url.path.contains('/rpc/')) {
              rpcCalls.add(request.url.path.split('/rpc/').last);
            }
            if (request.url.path.endsWith('/rest/v1/categorias')) {
              return http.Response(
                jsonEncode([
                  {'id_categoria': 1, 'nombre_categoria': 'Hortalizas'},
                ]),
                200,
              );
            }
            return http.Response(
              jsonEncode(<Map<String, dynamic>>[]),
              200,
              request: request,
            );
          }),
        );

        tester.view.physicalSize = const Size(1000, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final supabase = _TestSupabase(client, userId: 'buyer-1');
        final auth = _TestAuth(supabase, role: UserRole.buyer, uid: 'buyer-1');
        final productsVm = ProductsViewModel(
          productsRepository: ProductsRepository(supabaseService: supabase),
          organicOffersRepository: OrganicOffersRepository(
            supabaseService: supabase,
            service: OrganicOffersService(supabase, enabledOverride: false),
            storage: _MemoryStorage(),
            enabledOverride: false,
          ),
          organicEnabled: false,
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: productsVm,
              ),
            ],
            child: const MaterialApp(
              home: ProductsCatalogView(organicEnabled: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('buy-catalog-mode')), findsNothing);
        expect(rpcCalls, isNot(contains('agro_listar_ofertas_organicas')));
        expect(rpcCalls, isNot(contains('agro_consultar_oferta_organica')));
        expect(rpcCalls, isNot(contains('agro_contexto_consulta')));

        // Incluso con flag desactivado, tarjetas orgánicas/desconocidas bloquean commercialDetails.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  ConversationRequestCard(
                    request: _organicRequest(status: 'aceptada'),
                    commercialDetails: const Text('COMERCIAL_PROHIBIDO'),
                  ),
                  ConversationRequestCard(
                    request: _unknownRequest(),
                    commercialDetails: const Text('COMERCIAL_DESCONOCIDO'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Consulta orgánica'), findsOneWidget);
        expect(find.text('Contexto no compatible'), findsOneWidget);
        expect(find.text('COMERCIAL_PROHIBIDO'), findsNothing);
        expect(find.text('COMERCIAL_DESCONOCIDO'), findsNothing);
      },
    );
  });

  group(
    'ORG-05 Grupo C — Formulario, validaciones, doble pulsación y navegación',
    () {
      testWidgets(
        'valida cantidad, unidad entera, exceso y mensaje sin precio; evita doble envío, reutiliza UUID en reintento y devuelve conversación',
        (tester) async {
          tester.view.physicalSize = const Size(1000, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final sentBodies = <Map<String, dynamic>>[];
          var attempts = 0;
          final slowCompleter = Completer<void>();
          final storage = _MemoryStorage();

          final client = await makeClient(
            tester,
            MockClient((request) async {
              if (request.url.path.endsWith(
                '/rpc/agro_consultar_oferta_organica',
              )) {
                attempts++;
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                sentBodies.add(body);
                if (attempts == 1) {
                  throw http.ClientException('Timeout temporal');
                }
                await slowCompleter.future;
                return _jsonResponse('conv-org-99', request);
              }
              if (request.url.path.endsWith(
                '/rest/v1/chat03_tarjetas_solicitud',
              )) {
                return _jsonResponse(
                  _cardRow(
                    id: sentBodies.last['p_solicitud'] as String,
                    chatId: 'conv-org-99',
                    productId: 'prod-unid-1',
                    buyerId: 'producer-2',
                    recipientId: 'producer-1',
                    productName: 'Cajas de mango maduro',
                    unit: 'unidad',
                    quantity: 3,
                    message: sentBodies.last['p_mensaje'] as String,
                    status: 'pendiente',
                    context: 'organico',
                    organicCycle: 1,
                  ),
                  request,
                );
              }
              return _jsonResponse(<String, dynamic>{}, request);
            }),
          );

          final supabase = _TestSupabase(client, userId: 'producer-2');
          final repo = ContactRequestsRepository(
            supabaseService: supabase,
            storage: storage,
            organicEnabled: true,
          );
          const offer = OrganicOffer(
            productId: 'prod-unid-1',
            name: 'Cajas de mango maduro',
            quantity: 6,
            unit: ProductUnit.unidad,
            rawUnit: 'unidad',
            zone: 'Milagro, Guayas',
          );

          ContactRequest? result;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async {
                      result = await showModalBottomSheet<ContactRequest>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => OrganicConsultationFormSheet(
                          offer: offer,
                          repository: repo,
                          account: 'producer-2',
                        ),
                      );
                    },
                    child: const Text('Abrir'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Abrir'));
          await tester.pumpAndSettle();

          expect(find.text('Consultar oferta orgánica'), findsOneWidget);
          expect(find.text('Disponible: 6 unidades'), findsOneWidget);
          expect(find.text('Zona aproximada: Milagro, Guayas'), findsOneWidget);

          // Rechaza decimales cuando la unidad es `unidad`.
          await tester.enterText(
            find.byKey(const Key('organic-consult-quantity')),
            '1.5',
          );
          await tester.enterText(
            find.byKey(const Key('organic-consult-message')),
            'Hola, quisiera aprovechar estos residuos.',
          );
          await tester.ensureVisible(
            find.byKey(const Key('organic-consult-submit')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('organic-consult-submit')));
          await tester.pumpAndSettle();
          expect(
            find.text('Para unidades ingresa un numero entero positivo.'),
            findsOneWidget,
          );

          // Rechaza cantidades por encima de disponibilidad.
          await tester.enterText(
            find.byKey(const Key('organic-consult-quantity')),
            '9',
          );
          await tester.ensureVisible(
            find.byKey(const Key('organic-consult-submit')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('organic-consult-submit')));
          await tester.pumpAndSettle();
          expect(
            find.textContaining('supera la disponibilidad actual'),
            findsOneWidget,
          );

          // Mensaje sugerido sin precio ni moneda.
          final suggested = ContactRequest.buildOrganicInitialMessage(
            productName: offer.name,
            quantity: 3,
            unit: 'unidades',
          );
          expect(suggested.toLowerCase(), isNot(contains('precio')));
          expect(suggested, isNot(contains('\$')));

          await tester.enterText(
            find.byKey(const Key('organic-consult-quantity')),
            '3',
          );
          await tester.enterText(
            find.byKey(const Key('organic-consult-message')),
            suggested,
          );

          // Primer intento falla por red: conserva el mismo UUID y NO envía id_productor.
          await tester.ensureVisible(
            find.byKey(const Key('organic-consult-submit')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('organic-consult-submit')));
          await tester.pumpAndSettle();
          expect(attempts, 1);
          final firstUuid = sentBodies.first['p_solicitud'] as String;
          expect(sentBodies.first.containsKey('id_productor'), isFalse);
          expect(storage.values.values, contains(firstUuid));

          // Segundo intento: doble pulsación no dispara dos envíos y reutiliza el mismo UUID.
          await tester.ensureVisible(
            find.byKey(const Key('organic-consult-submit')),
          );
          await tester.pump();
          await tester.tap(find.byKey(const Key('organic-consult-submit')));
          await tester.pump();
          await tester.tap(find.byKey(const Key('organic-consult-submit')));
          await tester.pump();
          expect(attempts, 2);

          slowCompleter.complete();
          await tester.pumpAndSettle();

          expect(sentBodies[1]['p_solicitud'], firstUuid);
          expect(result, isNotNull);
          expect(result!.chatId, 'conv-org-99');
          expect(result!.isOrganic, isTrue);
          expect(storage.values, isEmpty);
        },
      );

      testWidgets(
        'productor en Comprar excluye sus productos, consulta oferta de otro productor y navega a /chat/:id?solicitud=; modo readOnly mantiene botón deshabilitado',
        (tester) async {
          final pushedLocations = <String>[];
          var rpcCalls = 0;
          String? lastRequestId;
          final client = await makeClient(
            tester,
            MockClient((request) async {
              final path = request.url.path;
              if (path.endsWith('/rest/v1/usuarios')) {
                return _jsonResponse({
                  'id_usuario': 'producer-2',
                  'tipos_usuario': {'nombre_tipo': 'producer'},
                }, request);
              }
              if (path.endsWith('/rest/v1/categorias_agricolas')) {
                return _jsonResponse([
                  {'id_categoria': 1, 'nombre_categoria': 'Hortalizas'},
                ], request);
              }
              if (path.endsWith('/rest/v1/productos')) {
                return _jsonResponse([
                  {
                    'id_producto': 'own-org-1',
                    'id_productor': 'producer-2',
                    'id_categoria': 1,
                    'id_fase_actual': 4,
                    'nombre_producto': 'Mi propio compost',
                    'cantidad_disponible': 10,
                    'precio_unitario': 0,
                    'unidad_medida': 'kg',
                    'estado_publicacion': false,
                    'categoria': {'nombre_categoria': 'Hortalizas'},
                    'fase': {'nombre_fase': 'Aprovechamiento orgánico'},
                    'fotografias_producto': <Object?>[],
                  },
                ], request);
              }
              if (path.endsWith('/rpc/agro_listar_ofertas_organicas')) {
                return _jsonResponse([
                  {
                    'id_producto': 'own-org-1',
                    'nombre': 'Mi propio compost',
                    'fotografia': null,
                    'cantidad': 10,
                    'unidad': 'kg',
                    'zona': 'Ibarra',
                  },
                  {
                    'id_producto': 'org-nav-1',
                    'nombre': 'Bagazo de caña',
                    'fotografia': null,
                    'cantidad': 15,
                    'unidad': 'kg',
                    'zona': 'Ibarra, Imbabura',
                  },
                ], request);
              }
              if (path.endsWith('/rpc/agro_consultar_oferta_organica')) {
                rpcCalls++;
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                lastRequestId = body['p_solicitud'] as String;
                return _jsonResponse('conv-nav-1', request);
              }
              if (path.endsWith('/rest/v1/chat03_tarjetas_solicitud')) {
                return _jsonResponse(
                  _cardRow(
                    id: lastRequestId!,
                    chatId: 'conv-nav-1',
                    productId: 'org-nav-1',
                    buyerId: 'producer-2',
                    recipientId: 'producer-1',
                    productName: 'Bagazo de caña',
                    unit: 'kg',
                    quantity: 5,
                    message: 'Hola',
                    status: 'pendiente',
                    context: 'organico',
                    organicCycle: 1,
                  ),
                  request,
                );
              }
              return _jsonResponse(<Map<String, dynamic>>[], request);
            }),
          );

          tester.view.physicalSize = const Size(1000, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final supabase = _TestSupabase(client, userId: 'producer-2');
          final auth = _TestAuth(
            supabase,
            role: UserRole.producer,
            uid: 'producer-2',
          );
          final productsVm = ProductsViewModel(
            productsRepository: ProductsRepository(supabaseService: supabase),
            organicOffersRepository: OrganicOffersRepository(
              supabaseService: supabase,
              service: OrganicOffersService(supabase, enabledOverride: true),
              storage: _MemoryStorage(),
              enabledOverride: true,
            ),
            organicEnabled: true,
          );
          await tester.runAsync(
            () => productsVm.loadMyPublications(force: true),
          );
          await tester.runAsync(() => productsVm.loadCategories());
          final contactRepo = ContactRequestsRepository(
            supabaseService: supabase,
            storage: _MemoryStorage(),
            organicEnabled: true,
          );

          // Primero validamos modo readOnly (admin en modo productor): botón bloqueado.
          auth.producerMode = true;
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthViewModel>.value(value: auth),
                ChangeNotifierProvider<ProductsViewModel>.value(
                  value: productsVm,
                ),
              ],
              child: MaterialApp(
                home: ProductsCatalogView(
                  initialOrganic: true,
                  organicEnabled: true,
                  contactRequestsRepository: contactRepo,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Mi propio compost'), findsNothing);
          expect(find.text('Bagazo de caña'), findsOneWidget);
          final readOnlyButton = tester.widget<OrganicChatConsultButton>(
            find.byType(OrganicChatConsultButton),
          );
          expect(readOnlyButton.onPressed, isNull);
          expect(find.text('Solo lectura en modo productor.'), findsOneWidget);

          // Luego como otro productor real (!readOnly): consulta y navega a la conversación.
          auth.producerMode = false;
          final router = GoRouter(
            initialLocation: AppRoutes.products,
            routes: [
              GoRoute(
                path: AppRoutes.products,
                builder: (_, _) => MultiProvider(
                  providers: [
                    ChangeNotifierProvider<AuthViewModel>.value(value: auth),
                    ChangeNotifierProvider<ProductsViewModel>.value(
                      value: productsVm,
                    ),
                  ],
                  child: ProductsCatalogView(
                    initialOrganic: true,
                    organicEnabled: true,
                    contactRequestsRepository: contactRepo,
                  ),
                ),
              ),
              GoRoute(
                path: '${AppRoutes.chatList}/:roomId',
                builder: (_, state) {
                  pushedLocations.add(state.uri.toString());
                  return const Scaffold(body: Text('DESTINO_CHAT_ORGANICO'));
                },
              ),
            ],
          );

          await tester.pumpWidget(MaterialApp.router(routerConfig: router));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.text('Consultar por chat'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Consultar por chat'));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const Key('organic-consult-quantity')),
            '5',
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const Key('organic-consult-submit')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('organic-consult-submit')));
          await tester.pumpAndSettle();

          expect(rpcCalls, 1);
          expect(pushedLocations, [
            '${AppRoutes.chatList}/conv-nav-1?solicitud=$lastRequestId',
          ]);
          expect(find.text('DESTINO_CHAT_ORGANICO'), findsOneWidget);
          await tester.pump(const Duration(seconds: 13));
          await tester.pumpAndSettle();
        },
      );
    },
  );

  group('ORG-05 Grupo C — ChatRoomView, tarjetas mixtas, retiro, reactivación y lectura', () {
    testWidgets(
      'maneja contextos mixtos en ChatRoomView, bloquea aceptación de oferta retirada, conserva historial aceptado, rechaza retirada y marca lectura solo al visualizar',
      (tester) async {
        final respondCalls = <Map<String, dynamic>>[];
        final markReadCalls = <Map<String, dynamic>>[];
        final contextCalls = <String>[];
        final sentPayloads = <Map<String, dynamic>>[];

        var reqRows = [
          _cardRow(
            id: 'sol-com-1',
            chatId: 'conv-pareja-1',
            productId: 'prod-com-1',
            buyerId: 'buyer-1',
            recipientId: 'producer-1',
            productName: 'Tomate riñón',
            unit: 'kg',
            quantity: 8,
            message: 'Consulta comercial tomate',
            status: 'aceptada',
            context: 'comercial',
            createdAt: '2026-12-18T09:00:00Z',
          ),
          _cardRow(
            id: 'sol-org-old',
            chatId: 'conv-pareja-1',
            productId: 'prod-org-old',
            buyerId: 'buyer-1',
            recipientId: 'producer-1',
            productName: 'Compost ciclo 1',
            unit: 'kg',
            quantity: 5,
            message: 'Consulta orgánica ciclo 1',
            status: 'aceptada',
            context: 'organico',
            organicCycle: 1,
            createdAt: '2026-12-18T10:00:00Z',
          ),
          _cardRow(
            id: 'sol-org-ret',
            chatId: 'conv-pareja-1',
            productId: 'prod-org-ret',
            buyerId: 'buyer-1',
            recipientId: 'producer-1',
            productName: 'Pulpa retirada',
            unit: 'kg',
            quantity: 4,
            message: 'Consulta orgánica retirada',
            status: 'pendiente',
            context: 'organico',
            organicCycle: 1,
            createdAt: '2026-12-18T11:00:00Z',
          ),
          _cardRow(
            id: 'sol-unk-1',
            chatId: 'conv-pareja-1',
            productId: 'prod-unk-1',
            buyerId: 'buyer-1',
            recipientId: 'producer-1',
            productName: 'Lote futuro',
            unit: 'kg',
            quantity: 2,
            message: 'Contexto futuro',
            status: 'aceptada',
            context: 'futuro_v2',
            createdAt: '2026-12-18T11:30:00Z',
          ),
        ];

        final client = await makeClient(
          tester,
          MockClient((request) async {
            final path = request.url.path;
            final query = request.url.queryParameters;
            if (path.endsWith('/rest/v1/conversaciones_privadas')) {
              if (query['select'] == 'habilitada_en') {
                return _jsonResponse({
                  'habilitada_en': '2026-12-18T09:30:00Z',
                }, request);
              }
              return _jsonResponse({
                'id_conversacion': 'conv-pareja-1',
                'usuario_menor': 'buyer-1',
                'usuario_mayor': 'producer-1',
                'creada_en': '2026-12-18T09:00:00Z',
                'habilitada_en': '2026-12-18T09:30:00Z',
                'conversaciones_chats_historicos': <Object?>[],
              }, request);
            }
            if (path.endsWith('/rest/v1/chat03_tarjetas_solicitud')) {
              return _jsonResponse(reqRows, request);
            }
            if (path.endsWith('/rest/v1/mensajes')) {
              if (request.method == 'POST') {
                final payload =
                    jsonDecode(request.body) as Map<String, dynamic>;
                sentPayloads.add(payload);
                return _jsonResponse(
                  {
                    'id_mensaje': 'msg-nuevo-1',
                    'id_conversacion': 'conv-pareja-1',
                    'id_remitente': 'producer-1',
                    'contenido': payload['contenido'],
                    'fecha_hora_envio': '2026-12-18T12:15:00Z',
                    'tipo_contenido': 'texto',
                  },
                  request,
                  status: 201,
                );
              }
              return _jsonResponse([
                {
                  'id_mensaje': 'msg-in-1',
                  'id_conversacion': 'conv-pareja-1',
                  'id_remitente': 'buyer-1',
                  'contenido': '¿A qué hora puedo retirar?',
                  'fecha_hora_envio': '2026-12-18T12:00:00Z',
                  'tipo_contenido': 'texto',
                },
              ], request);
            }
            if (path.endsWith('/rest/v1/chat04_lecturas') ||
                path.endsWith('/rest/v1/conversaciones_lecturas')) {
              return _jsonResponse({
                'leido_hasta': '2026-12-18T09:00:00Z',
              }, request);
            }
            if (path.endsWith('/rpc/agro_contexto_consulta')) {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              final reqId = body['p_solicitud'] as String;
              contextCalls.add(reqId);
              if (reqId == 'sol-org-old') {
                return _jsonResponse(
                  _contextRpcRow(
                    requestId: reqId,
                    chatId: 'conv-pareja-1',
                    productId: 'prod-org-old',
                    status: 'aceptada',
                    offerAvailable: false,
                    availableOrganic: 0,
                    canWrite: true,
                    cycle: 2,
                    allowsDelivery: true,
                  ),
                  request,
                );
              }
              return _jsonResponse(
                _contextRpcRow(
                  requestId: reqId,
                  chatId: 'conv-pareja-1',
                  productId: 'prod-org-ret',
                  status: reqRows
                      .firstWhere(
                        (r) => r['id_solicitud'] == reqId,
                      )['estado_solicitud']
                      .toString(),
                  offerAvailable: false,
                  availableOrganic: 0,
                  canWrite: true,
                  cycle: 1,
                  allowsDelivery: false,
                ),
                request,
              );
            }
            if (path.endsWith('/rpc/chat03_responder_solicitud')) {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              respondCalls.add(body);
              reqRows = reqRows
                  .map(
                    (row) => row['id_solicitud'] == body['p_solicitud']
                        ? {
                            ...row,
                            'estado_solicitud': body['p_aceptar'] == true
                                ? 'aceptada'
                                : 'rechazada',
                          }
                        : row,
                  )
                  .toList();
              return _jsonResponse('conv-pareja-1', request);
            }
            if (path.endsWith('/rpc/neg01_consultar')) {
              return _jsonResponse({
                'puede_ofertar': false,
                'unidad': 'kg',
                'fase': 'Venta directa',
                'negociaciones': <Object?>[],
              }, request);
            }
            if (path.endsWith('/rpc/chat04_marcar_lectura')) {
              markReadCalls.add(
                jsonDecode(request.body) as Map<String, dynamic>,
              );
              return _jsonResponse(null, request);
            }
            return _jsonResponse(<Map<String, dynamic>>[], request);
          }),
        );

        tester.view.physicalSize = const Size(1000, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final supabase = _TestSupabase(client, userId: 'producer-1');
        final chatRepo = ChatRepository(supabaseService: supabase);
        final requestsRepo = ContactRequestsRepository(
          supabaseService: supabase,
          storage: _MemoryStorage(),
          organicEnabled: true,
        );
        final changes = StreamController<void>.broadcast();
        addTearDown(changes.close);

        await tester.pumpWidget(
          MaterialApp(
            home: ChatRoomView(
              roomId: 'conv-pareja-1',
              repository: chatRepo,
              requestsRepository: requestsRepo,
              unifiedChanges: changes.stream,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(contextCalls, containsAll(['sol-org-old', 'sol-org-ret']));
        expect(markReadCalls, isNotEmpty);
        expect(find.text('Consulta orgánica'), findsNWidgets(2));
        expect(find.text('Contexto no compatible'), findsOneWidget);
        expect(find.text('Oferta ya no disponible'), findsNWidgets(2));
        // Sin botones activos de entrega orgánica (ORG-07).
        expect(find.text('Registrar entrega'), findsNothing);
        expect(find.text('Confirmar entrega'), findsNothing);

        // El compositor sigue habilitado tras retiro si hubo aceptación previa.
        expect(find.byType(TextField), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'Seguimos coordinando.');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();
        expect(sentPayloads, hasLength(1));

        // En tarjeta pendiente de oferta retirada: Aceptar deshabilitado, Rechazar activo.
        final pendingCardFinder = find.byKey(const ValueKey('sol-org-ret'));
        final acceptBtn = tester.widget<FilledButton>(
          find.descendant(
            of: pendingCardFinder,
            matching: find.widgetWithText(FilledButton, 'Aceptar'),
          ),
        );
        expect(acceptBtn.onPressed, isNull);

        await tester.tap(
          find.descendant(
            of: pendingCardFinder,
            matching: find.widgetWithText(OutlinedButton, 'Rechazar'),
          ),
        );
        await tester.pumpAndSettle();
        expect(respondCalls, [
          {'p_solicitud': 'sol-org-ret', 'p_aceptar': false},
        ]);
        expect(find.text('Rechazada'), findsOneWidget);
      },
    );

    testWidgets(
      'maneja retiro concurrente (42501 en chat03_responder_solicitud) al abrir ?solicitud= y recupera error de agro_contexto_consulta',
      (tester) async {
        var failContextFirst = true;
        var offerWithdrawnOnServer = false;

        final client = await makeClient(
          tester,
          MockClient((request) async {
            final path = request.url.path;
            final query = request.url.queryParameters;
            if (path.endsWith('/rest/v1/conversaciones_privadas')) {
              if (query['select'] == 'habilitada_en') {
                return _jsonResponse({'habilitada_en': null}, request);
              }
              return _jsonResponse({
                'id_conversacion': 'conv-race-1',
                'usuario_menor': 'buyer-1',
                'usuario_mayor': 'producer-1',
                'creada_en': '2026-12-18T10:00:00Z',
                'habilitada_en': null,
                'conversaciones_chats_historicos': <Object?>[],
              }, request);
            }
            if (path.endsWith('/rest/v1/chat03_tarjetas_solicitud')) {
              return _jsonResponse([
                _cardRow(
                  id: 'sol-race-1',
                  chatId: 'conv-race-1',
                  productId: 'prod-race-1',
                  buyerId: 'buyer-1',
                  recipientId: 'producer-1',
                  productName: 'Cáscara orgánica',
                  unit: 'kg',
                  quantity: 5,
                  message: '¿Puedo retirar 5 kg?',
                  status: 'pendiente',
                  context: 'organico',
                  organicCycle: 1,
                ),
              ], request);
            }
            if (path.endsWith('/rpc/agro_contexto_consulta')) {
              if (failContextFirst) {
                return _jsonResponse(
                  {
                    'code': 'PGRST202',
                    'message': 'Could not find the function',
                  },
                  request,
                  status: 404,
                );
              }
              return _jsonResponse(
                _contextRpcRow(
                  requestId: 'sol-race-1',
                  chatId: 'conv-race-1',
                  productId: 'prod-race-1',
                  status: 'pendiente',
                  offerAvailable: !offerWithdrawnOnServer,
                  availableOrganic: offerWithdrawnOnServer ? 0 : 8,
                  canWrite: false,
                ),
                request,
              );
            }
            if (path.endsWith('/rpc/chat03_responder_solicitud')) {
              offerWithdrawnOnServer = true;
              return _jsonResponse(
                {'code': '42501', 'message': 'Oferta ya no disponible'},
                request,
                status: 403,
              );
            }
            return _jsonResponse(<Map<String, dynamic>>[], request);
          }),
        );

        tester.view.physicalSize = const Size(1000, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        tester.view.physicalSize = const Size(1000, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final supabase = _TestSupabase(client, userId: 'producer-1');
        final chatRepo = ChatRepository(supabaseService: supabase);
        final requestsRepo = ContactRequestsRepository(
          supabaseService: supabase,
          storage: _MemoryStorage(),
          organicEnabled: true,
        );
        final changes = StreamController<void>.broadcast();
        addTearDown(changes.close);

        await tester.pumpWidget(
          MaterialApp(
            home: ChatRoomView(
              roomId: 'conv-race-1',
              requestId: 'sol-race-1',
              repository: chatRepo,
              requestsRepository: requestsRepo,
              unifiedChanges: changes.stream,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Con falla inicial en agro_contexto_consulta, el bottom sheet muestra error y Reintentar.
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Reintentar'),
          ),
          findsOneWidget,
        );

        // Reintentar carga el contexto disponible.
        failContextFirst = false;
        await tester.tap(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Reintentar'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Oferta disponible'),
          ),
          findsOneWidget,
        );

        // Al pulsar Aceptar cuando el servidor ya retiró la oferta (42501), informa sin habilitar escritura.
        await tester.tap(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.widgetWithText(FilledButton, 'Aceptar'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Esta oferta orgánica ya no está disponible para aceptar.'),
          findsOneWidget,
        );
        expect(
          tester.widget<TextField>(find.byType(TextField)).enabled,
          isFalse,
        );
        expect(find.text('Oferta ya no disponible'), findsOneWidget);
      },
    );

    testWidgets(
      'ConversationRequestCard muestra commercialDetails solo en comercial y lo oculta en orgánica y desconocida',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  ConversationRequestCard(
                    request: _commercialRequest(status: 'aceptada'),
                    commercialDetails: const Text('DETALLE_COMERCIAL_VISIBLE'),
                  ),
                  ConversationRequestCard(
                    request: _organicRequest(status: 'aceptada'),
                    organicContext: _organicContext(
                      status: 'aceptada',
                      offerAvailable: true,
                      availableOrganic: 12,
                    ),
                    commercialDetails: const Text('DETALLE_ORGANICO_OCULTO'),
                  ),
                  ConversationRequestCard(
                    request: _unknownRequest(),
                    commercialDetails: const Text('DETALLE_DESCONOCIDO_OCULTO'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('DETALLE_COMERCIAL_VISIBLE'), findsOneWidget);
        expect(find.text('DETALLE_ORGANICO_OCULTO'), findsNothing);
        expect(find.text('DETALLE_DESCONOCIDO_OCULTO'), findsNothing);
        expect(find.text('Consulta orgánica'), findsOneWidget);
        expect(find.text('Oferta disponible'), findsOneWidget);
      },
    );
  });

  group('ORG-05 Grupo C — ContactRequestsView y rutas de notificación', () {
    testWidgets(
      'ContactRequestsView diferencia contexto orgánico, bloquea aceptar oferta retirada y navega con ?solicitud=',
      (tester) async {
        final pushed = <String>[];
        final client = await makeClient(
          tester,
          MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/rest/v1/chat03_tarjetas_solicitud')) {
              return _jsonResponse([
                _cardRow(
                  id: 'sol-view-1',
                  chatId: 'conv-pareja-1',
                  productId: 'prod-org-view',
                  buyerId: 'buyer-1',
                  recipientId: 'producer-1',
                  productName: 'Rastrojo de maíz',
                  unit: 'kg',
                  quantity: 5,
                  message: 'Consulta orgánica pendiente',
                  status: 'pendiente',
                  context: 'organico',
                  organicCycle: 1,
                ),
                _cardRow(
                  id: 'sol-view-com',
                  chatId: 'conv-pareja-1',
                  productId: 'prod-com-view',
                  buyerId: 'buyer-1',
                  recipientId: 'producer-1',
                  productName: 'Papa chola',
                  unit: 'kg',
                  quantity: 8,
                  message: 'Consulta comercial aceptada',
                  status: 'aceptada',
                  context: 'comercial',
                ),
              ], request);
            }
            if (path.endsWith('/rpc/agro_contexto_consulta')) {
              return _jsonResponse(
                _contextRpcRow(
                  requestId: 'sol-view-1',
                  chatId: 'conv-pareja-1',
                  productId: 'prod-org-view',
                  status: 'pendiente',
                  offerAvailable: false,
                  availableOrganic: 0,
                  canWrite: false,
                ),
                request,
              );
            }
            return _jsonResponse(<Map<String, dynamic>>[], request);
          }),
        );

        tester.view.physicalSize = const Size(1000, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final supabase = _TestSupabase(client, userId: 'producer-1');
        final repo = ContactRequestsRepository(
          supabaseService: supabase,
          storage: _MemoryStorage(),
          organicEnabled: true,
        );
        final changes = StreamController<void>.broadcast();
        addTearDown(changes.close);

        final router = GoRouter(
          initialLocation: AppRoutes.contactRequests,
          routes: [
            GoRoute(
              path: AppRoutes.contactRequests,
              builder: (_, _) => Scaffold(
                body: ContactRequestsView(
                  repository: repo,
                  unifiedChanges: changes.stream,
                ),
              ),
            ),
            GoRoute(
              path: '${AppRoutes.chatList}/:roomId',
              builder: (_, state) {
                pushed.add(state.uri.toString());
                return const Scaffold(body: Text('CHAT_DESDE_SOLICITUDES'));
              },
            ),
          ],
        );

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();

        expect(find.text('Consulta orgánica'), findsOneWidget);
        expect(find.text('Oferta ya no disponible'), findsOneWidget);

        final acceptBtn = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Aceptar y abrir chat'),
        );
        expect(acceptBtn.onPressed, isNull);

        await tester.tap(find.text('Abrir conversación'));
        await tester.pumpAndSettle();
        expect(pushed, [
          '${AppRoutes.chatList}/conv-pareja-1?solicitud=sol-view-com',
        ]);
      },
    );

    test('chatNotificationRoute resuelve consultas orgánicas hacia /chat/:id?solicitud= y conserva respaldo', () async {
      final location = await chatNotificationRoute(
        kind: 'contact_request',
        requestId: 'sol-org-noti-1',
        resolveRequest: (_) async => 'conv-pareja-noti',
      );
      expect(
        location,
        '${AppRoutes.chatList}/conv-pareja-noti?solicitud=sol-org-noti-1',
      );

      final fallback = await chatNotificationRoute(
        kind: 'contact_request',
        requestId: 'sol-org-noti-2',
        resolveRequest: (_) async => throw Exception('RPC unavailable'),
      );
      expect(fallback, AppRoutes.contactRequests);
    });
  });
}
