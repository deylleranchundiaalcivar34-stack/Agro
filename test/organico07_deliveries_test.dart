import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:proyecto_agro/core/network/module_controls.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/chat/data/models/consultation_context.dart';
import 'package:proyecto_agro/features/chat/data/models/contact_request.dart';
import 'package:proyecto_agro/features/chat/data/models/organic_delivery.dart';
import 'package:proyecto_agro/features/chat/data/repositories/organic_deliveries_repository.dart';
import 'package:proyecto_agro/features/chat/data/services/organic_deliveries_service.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/conversation_request_card.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/organic_delivery_section.dart';
import 'package:proyecto_agro/features/products/data/models/organic_offer.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MemoryStorage extends Fake implements SharedPreferencesAsync {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }
}

class _TestSupabase extends SupabaseService {
  _TestSupabase(this._client, this.userId);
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

ContactRequest _organicRequest({String status = 'aceptada'}) => ContactRequest(
  id: 'sol-org-1',
  productId: 'prod-org-1',
  buyerId: 'buyer-1',
  recipientId: 'producer-1',
  chatId: 'conv-1',
  productName: 'Uvas Patateñas',
  buyerName: 'Comprador Org',
  productUnit: 'lb',
  quantity: 2,
  initialMessage: 'Solicito retiro orgánico',
  status: status,
  createdAt: DateTime(2026, 12, 20, 9),
  isUnified: true,
  contextType: ConsultationContextType.organic,
  organicCycle: 0,
);

ConsultationContext _organicContext({
  bool offerAvailable = true,
  double availableOrganic = 5,
  bool allowsDelivery = true,
}) => ConsultationContext(
  requestId: 'sol-org-1',
  conversationId: 'conv-1',
  productId: 'prod-org-1',
  contextType: ConsultationContextType.organic,
  requestStatus: 'aceptada',
  productName: 'Uvas Patateñas',
  requestedQuantity: 2,
  canWrite: true,
  allowsCommercialOperations: false,
  allowsOrganicDelivery: allowsDelivery,
  unit: ProductUnit.lb,
  rawUnit: 'lb',
  offerAvailable: offerAvailable,
  availableOrganic: availableOrganic,
);

void main() {
  test('Por defecto los flags orgánicos están desactivados y no emiten RPC', () async {
    expect(organicOffersEnabled, isFalse);
    expect(organicDeliveriesEnabled, isFalse);

    var calls = 0;
    final client = SupabaseClient(
      'https://example.supabase.co',
      'anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        calls++;
        return http.Response('[]', 200, request: request);
      }),
    );
    addTearDown(client.dispose);

    final repo = OrganicDeliveriesRepository(
      _TestSupabase(client, 'producer-1'),
      storage: _MemoryStorage(),
    );
    expect(repo.isEnabled, isFalse);
    expect(await repo.list('producer-1', conversationId: 'conv-1'), isEmpty);
    await expectLater(
      repo.register(requestId: 'sol-org-1', quantity: 2),
      throwsA(
        isA<OrganicDeliveryException>().having(
          (e) => e.kind,
          'kind',
          OrganicDeliveryErrorKind.unavailable,
        ),
      ),
    );
    expect(calls, 0);
  });

  test('ModuleControls distingue ORG07_DESHABILITADA de ORG03 y FASE073', () {
    const org07 = PostgrestException(
      message: 'Entregas desactivadas',
      code: '55000',
      details: 'ORG07_DESHABILITADA',
    );
    const org03 = PostgrestException(
      message: 'Ofertas desactivadas',
      code: '55000',
      details: 'ORG03_DESHABILITADA',
    );
    const fase073 = PostgrestException(
      message: 'Tipos desactivados',
      code: '55000',
      details: 'FASE073_DESHABILITADA',
    );
    expect(ModuleControls.organicDeliveriesDisabled(org07), isTrue);
    expect(ModuleControls.organicOffersDisabled(org07), isFalse);
    expect(ModuleControls.organicDeliveriesDisabled(org03), isFalse);
    expect(ModuleControls.organicDeliveriesDisabled(fase073), isFalse);

    final mapped = OrganicDeliveriesService.mapFailure(org07);
    expect(mapped.kind, OrganicDeliveryErrorKind.unavailable);
    expect(mapped.preserveRetryKey, isFalse);
  });

  test('Repositorio reusa exactamente el mismo UUID p_clave al reintentar tras fallo de red', () async {
    final recordedKeys = <String>[];
    var failNext = true;

    final client = SupabaseClient(
      'https://example.supabase.co',
      'anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        recordedKeys.add(body['p_clave'] as String);
        if (failNext) {
          throw const SocketException('Sin conexión');
        }
        return http.Response(
          jsonEncode({
            'id_entrega': 'ent-1',
            'id_solicitud': 'sol-org-1',
            'id_conversacion': 'conv-1',
            'id_producto': 'prod-org-1',
            'producto_nombre': 'Uvas Patateñas',
            'id_productor': 'producer-1',
            'id_receptor': 'buyer-1',
            'ciclo_organico': 0,
            'origen_tipo': 'conciliacion',
            'cantidad': 2,
            'unidad': 'lb',
            'estado': 'pendiente',
            'revision': 1,
            'registrado_por': 'producer-1',
            'disponible_organico': 3,
            'oferta_activa': true,
          }),
          200,
          request: request,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(client.dispose);

    final repo = OrganicDeliveriesRepository(
      _TestSupabase(client, 'producer-1'),
      storage: _MemoryStorage(),
      enabledOverride: true,
    );

    await expectLater(
      repo.register(
        requestId: 'sol-org-1',
        quantity: 2,
        observation: 'Lote fresco',
      ),
      throwsA(
        isA<OrganicDeliveryException>().having(
          (e) => e.preserveRetryKey,
          'preserveRetryKey',
          isTrue,
        ),
      ),
    );
    final savedPending = await repo.pendingOperation('producer-1', 'reg.sol-org-1');
    expect(savedPending, isNotNull);
    expect(savedPending!.key, recordedKeys.single);

    failNext = false;
    final confirmed = await repo.register(
      requestId: 'sol-org-1',
      quantity: 2,
      observation: 'Lote fresco',
    );
    expect(confirmed.id, 'ent-1');
    expect(confirmed.availableOrganicAfter, 3);
    expect(recordedKeys.length, 2);
    expect(recordedKeys[0], recordedKeys[1]);
    expect(await repo.pendingOperation('producer-1', 'reg.sol-org-1'), isNull);
  });

  testWidgets(
    'OrganicDeliverySection: productor registra, lote agotado oculta alta pero permite al receptor confirmar o cancelar, y tarjetas comerciales quedan aisladas',
    timeout: const Timeout(Duration(seconds: 20)),
    (tester) async {
      final db = <Map<String, dynamic>>[];
      var seq = 0;

      final client = SupabaseClient(
        'https://example.supabase.co',
        'anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          final fn = request.url.pathSegments.last;
          final body = request.body.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(request.body) as Map<String, dynamic>;
          if (fn == 'agro_listar_entregas_organicas') {
            return http.Response(
              jsonEncode(db),
              200,
              request: request,
              headers: const {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (fn == 'agro_organico_entrega_operar') {
            final accion = body['p_accion'];
            if (accion == 'registrar') {
              seq++;
              final row = <String, dynamic>{
                'id_entrega': 'ent-$seq',
                'id_solicitud': 'sol-org-1',
                'id_conversacion': 'conv-1',
                'id_producto': 'prod-org-1',
                'producto_nombre': 'Uvas Patateñas',
                'id_productor': 'producer-1',
                'id_receptor': 'buyer-1',
                'ciclo_organico': 0,
                'origen_tipo': 'conciliacion',
                'cantidad': body['p_cantidad'],
                'unidad': 'lb',
                'observacion': body['p_observacion'],
                'estado': 'pendiente',
                'revision': 1,
                'registrado_por': 'producer-1',
                'creado_en': '2026-12-20T09:10:00Z',
                'disponible_organico': 0,
                'oferta_activa': false,
              };
              db.insert(0, row);
              return http.Response(
                jsonEncode(row),
                200,
                request: request,
                headers: const {'content-type': 'application/json; charset=utf-8'},
              );
            }
            if (accion == 'confirmar') {
              final existing = db.firstWhere(
                (e) => e['id_entrega'] == body['p_referencia'],
              );
              existing['estado'] = 'confirmada';
              existing['revision'] = (existing['revision'] as int) + 1;
              existing['confirmado_por'] = 'buyer-1';
              existing['confirmado_en'] = '2026-12-20T09:20:00Z';
              return http.Response(
                jsonEncode(existing),
                200,
                request: request,
                headers: const {'content-type': 'application/json; charset=utf-8'},
              );
            }
            if (accion == 'cancelar') {
              final existing = db.firstWhere(
                (e) => e['id_entrega'] == body['p_referencia'],
              );
              existing['estado'] = 'cancelada';
              existing['revision'] = (existing['revision'] as int) + 1;
              existing['motivo_cancelacion'] = body['p_observacion'];
              existing['oferta_activa'] = false;
              existing['disponible_organico'] = 5;
              return http.Response(
                jsonEncode(existing),
                200,
                request: request,
                headers: const {'content-type': 'application/json; charset=utf-8'},
              );
            }
          }
          return http.Response(
            '[]',
            200,
            request: request,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(() {
        unawaited(client.dispose());
      });

      // 1. Productor registra entrega de 5 lb (agotando oferta).
      final changes = StreamController<void>.broadcast();
      addTearDown(() {
        unawaited(changes.close());
      });
      var contextRefreshes = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ConversationRequestCard(
                request: _organicRequest(),
                organicContext: _organicContext(),
                organicDeliverySection: OrganicDeliverySection(
                  request: _organicRequest(),
                  conversationId: 'conv-1',
                  account: 'producer-1',
                  readOnly: false,
                  organicContext: _organicContext(),
                  supabaseService: _TestSupabase(client, 'producer-1'),
                  storage: _MemoryStorage(),
                  changes: changes.stream,
                  enabledOverride: true,
                  onDeliveryChanged: () => contextRefreshes++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Entregas orgánicas'), findsOneWidget);
      await tester.tap(find.text('Registrar entrega'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.enterText(
        find.widgetWithText(TextField, 'Cantidad (libras)'),
        '5',
      );
      await tester.tap(find.text('Confirmar registro'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(db.length, 1);
      expect(contextRefreshes, 1);
      expect(find.text('Pendiente de confirmación'), findsOneWidget);
      // El productor puede cancelar, nunca confirmar la recepción.
      expect(find.text('Cancelar entrega'), findsOneWidget);
      expect(find.text('Confirmar recepción'), findsNothing);

      // 2. Misma conversación tras agotarse la oferta (oferta disponible=false), vista del receptor.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ConversationRequestCard(
                request: _organicRequest(),
                organicContext: _organicContext(
                  offerAvailable: false,
                  availableOrganic: 0,
                  allowsDelivery: false,
                ),
                organicDeliverySection: OrganicDeliverySection(
                  key: const ValueKey('buyer-view'),
                  request: _organicRequest(),
                  conversationId: 'conv-1',
                  account: 'buyer-1',
                  readOnly: false,
                  organicContext: _organicContext(
                    offerAvailable: false,
                    availableOrganic: 0,
                    allowsDelivery: false,
                  ),
                  supabaseService: _TestSupabase(client, 'buyer-1'),
                  storage: _MemoryStorage(),
                  changes: changes.stream,
                  enabledOverride: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Registrar entrega'), findsNothing);
      expect(find.text('Confirmar recepción'), findsOneWidget);
      await tester.tap(find.text('Confirmar recepción'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Confirmar recepción').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(db.single['estado'], 'confirmada');
      expect(find.text('Recepción confirmada'), findsOneWidget);

      // 3. Aislamiento comercial: tarjeta comercial nunca renderiza entregas orgánicas.
      final commercialReq = ContactRequest(
        id: 'sol-com-1',
        productId: 'prod-com-1',
        buyerId: 'buyer-1',
        recipientId: 'producer-1',
        chatId: 'conv-1',
        productName: 'Papa Chola',
        buyerName: 'Comprador',
        productUnit: 'kg',
        quantity: 2,
        initialMessage: 'Consulta comercial',
        status: 'aceptada',
        createdAt: DateTime(2026, 12, 20),
        isUnified: true,
        contextType: ConsultationContextType.commercial,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConversationRequestCard(
              request: commercialReq,
              organicDeliverySection: const Text('NO_DEBE_VER_ORG'),
              commercialDetails: const Text('PANEL_COMERCIAL_OK'),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('PANEL_COMERCIAL_OK'), findsOneWidget);
      expect(find.text('NO_DEBE_VER_ORG'), findsNothing);
    },
  );
}
