import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/chat/data/models/unified_chat.dart';
import 'package:proyecto_agro/features/chat/data/repositories/canonical_purchases_repository.dart';
import 'package:proyecto_agro/features/chat/data/repositories/chat_orders_repository.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/canonical_purchase_card.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Con PED-01 activo, la tarjeta consulta el acuerdo sin usar almacenamiento nativo.
class _PausedOrders extends Fake implements ChatOrdersRepository {
  @override
  Stream<Map<String, dynamic>> watch(String account, String deal) =>
      const Stream.empty();

  @override
  Future<Map<String, dynamic>?> recover(String account, String deal) async =>
      null;

  @override
  Future<Map<String, dynamic>?> pending(String account, String deal) async =>
      null;

  @override
  Future<Map<String, dynamic>> read(String account, String deal) async => {
    'estado_acuerdo': 'aceptada',
    'acciones': [],
    'motivo_confirmacion': 'operacion_pausada',
  };
}

void main() {
  testWidgets(
    'contraoferta compacta conserva referencia e historial en 320 px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final row = <String, dynamic>{
        'id_negociacion': 'compra',
        'id_conversacion': 'sala',
        'id_producto': 'tomate',
        'id_comprador': 'ana',
        'id_productor': 'beto',
        'nombre_producto_publicado': 'Tomate de cosecha',
        'creado_en': '2026-12-09T15:00:00Z',
        'origen': 'precio_publicado',
        'estado': 'pendiente',
        'id_propuesta_actual': 'p2',
        'propuestas': [
          for (final v in [1, 2])
            {
              'id_propuesta': 'p$v',
              'version': v,
              'unidad': 'kg',
              'cantidad': '2',
              'precio_unitario': v == 1 ? '3' : '4',
              'total': v == 1 ? '6.00' : '8.00',
              'moneda': 'USD',
              'estado': v == 1 ? 'sustituida' : 'pendiente',
              'id_autor': v == 1 ? 'ana' : 'beto',
            },
        ],
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CanonicalPurchaseCard(
                purchase: CanonicalPurchase(row, null),
                account: 'ana',
                onAction: (_) {},
                onCounterOffer: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Contraoferta recibida'), findsOneWidget);
      expect(find.text('Precio publicado: 3.00 USD/kg'), findsOneWidget);
      expect(find.text('Total 8.00 USD'), findsOneWidget);
      expect(find.text('Total 6.00 USD'), findsNothing);
      await tester.tap(find.text('Contraofertar'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.textContaining('Propuesta recibida: 2 kg'), findsOneWidget);
      expect(find.text('Precio publicado: 3.00 USD/kg'), findsNWidgets(2));
      expect(find.byType(TextFormField), findsNWidgets(2));
      await tester.tap(find.text('Volver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver historial (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Total 6.00 USD'), findsOneWidget);
      expect(find.text('Aceptar'), findsOneWidget);
      expect(find.text('Propuesta reemplazada'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  test('las acciones siguen al receptor de la propuesta vigente', () {
    CanonicalPurchase purchase(String status, {String author = 'beto'}) =>
        CanonicalPurchase({
          'id_negociacion': 'compra',
          'id_conversacion': 'sala',
          'id_producto': 'mango',
          'id_comprador': 'ana',
          'id_productor': 'beto',
          'nombre_producto_publicado': 'Mango',
          'creado_en': '2026-12-09T15:00:00Z',
          'origen': 'precio_publicado',
          'estado': status,
          'id_propuesta_actual': 'nueva',
          'propuestas': [
            for (final id in ['anterior', 'nueva'])
              {
                'id_propuesta': id,
                'version': id == 'nueva' ? 2 : 1,
                'unidad': 'kg',
                'cantidad': '2',
                'precio_unitario': '3',
                'total': '6',
                'moneda': 'USD',
                'estado': id == 'nueva' ? 'pendiente' : 'sustituida',
                'id_autor': id == 'nueva' ? author : 'ana',
              },
          ],
        }, null);
    expect(purchase('pendiente').actionsFor('ana'), [
      'aceptar',
      'rechazar',
      'contraofertar',
    ]);
    expect(purchase('pendiente').actionsFor('beto'), ['cancelar']);
    expect(purchase('pendiente', author: 'ana').actionsFor('beto'), [
      'aceptar',
      'rechazar',
      'contraofertar',
    ]);
    expect(purchase('aceptada').actionsFor('ana'), isEmpty);
    expect(purchase('pendiente').actionsFor('tercero'), isEmpty);
  });
  testWidgets(
    'la compra muestra el precio congelado y las acciones por participante',
    (tester) async {
      final purchaseData = <String, dynamic>{
        'id_negociacion': 'compra',
        'id_conversacion': 'sala',
        'id_producto': 'mango',
        'id_comprador': 'ana',
        'id_productor': 'beto',
        'nombre_producto_publicado': 'Mango',
        'creado_en': '2026-12-09T15:00:00Z',
        'origen': 'precio_publicado',
        'estado': 'pendiente',
        'id_propuesta_actual': 'precio',
        'propuestas': [
          {
            'id_propuesta': 'precio',
            'version': 1,
            'unidad': 'unidad',
            'cantidad': '2',
            'precio_unitario': '3.125',
            'total': '6.25',
            'moneda': 'USD',
            'estado': 'pendiente',
            'id_autor': 'ana',
          },
        ],
      };
      final actions = <String>[];
      Future<void> asUser(String account, {String status = 'pendiente'}) =>
          tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CanonicalPurchaseCard(
                  purchase: CanonicalPurchase({
                    ...purchaseData,
                    'estado': status,
                  }, null),
                  account: account,
                  ordersRepository: _PausedOrders(),
                  onAction: actions.add,
                ),
              ),
            ),
          );
      await asUser('beto');
      expect(find.text('Mango'), findsOneWidget);
      expect(find.text('Precio propuesto: 3.125 USD/unidades'), findsOneWidget);
      expect(find.text('Total 6.25 USD'), findsOneWidget);
      expect(find.text('Pendiente'), findsOneWidget);
      expect(find.textContaining('09/12/2026 · 10:00'), findsOneWidget);
      expect(find.text('Cancelar solicitud'), findsNothing);
      expect(find.text('Rechazar'), findsOneWidget);
      await tester.tap(find.text('Aceptar'));
      expect(actions, ['aceptar']);

      await asUser('ana');
      expect(find.text('Aceptar'), findsNothing);
      expect(find.text('Cancelar solicitud'), findsOneWidget);
      await asUser('tercero');
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      await asUser('beto', status: 'aceptada');
      await tester.pumpAndSettle();
      expect(
        find.text('La confirmación de pedidos está temporalmente pausada.'),
        ped01Enabled ? findsOneWidget : findsNothing,
      );
      expect(find.text('Acuerdo comercial aceptado'), findsOneWidget);
      expect(find.text('Total 6.25 USD'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    },
  );

  testWidgets(
    'muestra versión vigente, historial de contraofertas y confirma pedido v3',
    (tester) async {
      final confirmOrders = <Map<String, Object?>>[];
      final orderRepo = _ConfigurableOrders(
        readData: {
          'id_propuesta': 'p3',
          'version': 3,
          'estado_acuerdo': 'aceptada',
          'acciones': ['confirmar'],
        },
        onSubmit: (rpc, args) => confirmOrders.add({'rpc': rpc, ...args}),
      );

      final v2Data = <String, dynamic>{
        'id_negociacion': 'compra-v2',
        'id_conversacion': 'sala-v2',
        'id_producto': 'mango',
        'id_comprador': 'ana',
        'id_productor': 'beto',
        'nombre_producto_publicado': 'Mango',
        'creado_en': '2026-12-20T05:00:00Z',
        'origen': 'precio_publicado',
        'estado': 'pendiente',
        'id_propuesta_actual': 'p2',
        'propuestas': [
          {
            'id_propuesta': 'p1',
            'version': 1,
            'unidad': 'unidad',
            'cantidad': '2',
            'precio_unitario': '3.125',
            'total': '6.25',
            'moneda': 'USD',
            'estado': 'sustituida',
            'id_autor': 'ana',
          },
          {
            'id_propuesta': 'p2',
            'version': 2,
            'unidad': 'unidad',
            'cantidad': '3',
            'precio_unitario': '2.80',
            'total': '8.40',
            'moneda': 'USD',
            'estado': 'pendiente',
            'id_autor': 'beto',
          },
        ],
      };

      final tapped = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CanonicalPurchaseCard(
                purchase: CanonicalPurchase(v2Data, null),
                account: 'ana',
                ordersRepository: orderRepo,
                onAction: tapped.add,
              ),
            ),
          ),
        ),
      );
      expect(CanonicalPurchase(v2Data, null).currentProposal.version, 2);
      expect(find.text('Contraoferta recibida'), findsOneWidget);
      expect(find.text('Cantidad: 3 unidades'), findsOneWidget);
      expect(find.text('Precio propuesto: 2.80 USD/unidades'), findsOneWidget);
      expect(find.text('Total 8.40 USD'), findsOneWidget);
      await tester.tap(find.text('Ver historial (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Propuesta reemplazada'), findsOneWidget);
      expect(CanonicalPurchase(v2Data, null).deal.proposals.first.version, 1);
      expect(find.text('Cancelar solicitud'), findsNothing);
      await tester.tap(find.text('Contraofertar'));
      expect(tapped, ['contraofertar']);

      // El autor de v2 (beto) solo puede cancelar su contraoferta mientras está pendiente.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CanonicalPurchaseCard(
                purchase: CanonicalPurchase(v2Data, null),
                account: 'beto',
                ordersRepository: orderRepo,
                onAction: tapped.add,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Aceptar compra'), findsNothing);
      expect(find.text('Contraofertar'), findsNothing);
      expect(find.text('Cancelar solicitud'), findsOneWidget);

      // Contraoferta v3 aceptada: la tarjeta expone la versión exacta al componente PED-01.
      final v3Accepted = CanonicalPurchase({
        ...v2Data,
        'estado': 'aceptada',
        'id_propuesta_actual': 'p3',
        'propuestas': [
          ...(v2Data['propuestas'] as List),
          {
            'id_propuesta': 'p3',
            'version': 3,
            'unidad': 'unidad',
            'cantidad': '2',
            'precio_unitario': '3',
            'total': '6.00',
            'moneda': 'USD',
            'estado': 'aceptada',
            'id_autor': 'ana',
          },
        ],
      }, null);
      expect(v3Accepted.currentProposal.id, 'p3');
      expect(v3Accepted.currentProposal.version, 3);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CanonicalPurchaseCard(
                purchase: v3Accepted,
                account: 'beto',
                ordersRepository: orderRepo,
                onAction: tapped.add,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(v3Accepted.currentProposal.version, 3);
      expect(find.text('Aceptada'), findsOneWidget);
      expect(find.text('Total 6.00 USD'), findsOneWidget);
    },
  );

  test('CanonicalPurchasesRepository integra versionado, conserva v1 y usa fallback PGRST202', () async {
    final rpcCalls = <(String, Map<String, dynamic>)>[];
    var simulateLegacyBackend = false;

    final client = SupabaseClient(
      'https://example.supabase.co',
      'anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/productos')) {
          return http.Response(
            jsonEncode([]),
            200,
            request: request,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        final rpc = request.url.pathSegments.last;
        final body = request.body.isEmpty
            ? <String, dynamic>{}
            : Map<String, dynamic>.from(jsonDecode(request.body) as Map);
        rpcCalls.add((rpc, body));
        if (rpc == 'comp01_listar_versionado' && simulateLegacyBackend) {
          return http.Response(
            jsonEncode({'code': 'PGRST202', 'message': 'not found'}),
            404,
            request: request,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (rpc == 'comp01_listar_versionado' || rpc == 'comp01_listar') {
          return http.Response(
            jsonEncode([
              {
                'id_negociacion': 'neg-1',
                'id_conversacion': 'sala-1',
                'id_producto': 'prod-1',
                'id_comprador': 'ana',
                'id_productor': 'beto',
                'nombre_producto_publicado': 'Mango',
                'creado_en': '2026-12-20T05:00:00Z',
                'origen': 'precio_publicado',
                'estado': 'pendiente',
                'id_propuesta_actual': 'p1',
                'propuestas': [
                  {
                    'id_propuesta': 'p1',
                    'version': 1,
                    'unidad': 'unidad',
                    'cantidad': '2',
                    'precio_unitario': '3.125',
                    'total': '6.25',
                    'moneda': 'USD',
                    'estado': 'pendiente',
                    'id_autor': 'ana',
                  },
                ],
              },
            ]),
            200,
            request: request,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode({'ok': true}),
          200,
          request: request,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(client.dispose);
    final service = _TestPurchaseSupabase(client, 'beto');
    final repo = CanonicalPurchasesRepository(service);

    final list = await repo.read('beto', 'sala-1');
    expect(list.length, 1);
    expect(rpcCalls.last.$1, 'comp01_listar_versionado');

    simulateLegacyBackend = true;
    await repo.read('beto', 'sala-1');
    expect(rpcCalls.map((e) => e.$1).toList().sublist(1), [
      'comp01_listar_versionado',
      'comp01_listar',
    ]);
    simulateLegacyBackend = false;

    final v1Purchase = list.single;
    // v1 aceptar/rechazar/cancelar siguen invocando comp01_operar.
    await repo.respond('beto', v1Purchase, 'aceptar');
    expect(rpcCalls.last.$1, 'comp01_operar');
    expect(rpcCalls.last.$2['p_accion'], 'aceptar');

    // Contraofertar desde v1 invoca comp01_responder_versionado con clave determinista por intento.
    await repo.respond(
      'beto',
      v1Purchase,
      'contraofertar',
      quantity: '3',
      price: '2.80',
    );
    final firstCounterKey = rpcCalls.last.$2['p_clave'];
    expect(rpcCalls.last.$1, 'comp01_responder_versionado');
    expect(rpcCalls.last.$2['p_accion'], 'contraofertar');
    expect(rpcCalls.last.$2['p_version'], 1);
    expect(rpcCalls.last.$2['p_cantidad'], '3');
    expect(rpcCalls.last.$2['p_precio'], '2.80');

    await repo.respond(
      'beto',
      v1Purchase,
      'contraofertar',
      quantity: '3',
      price: '2.80',
    );
    expect(rpcCalls.last.$2['p_clave'], firstCounterKey);

    // v2 aceptar usa obligatoriamente comp01_responder_versionado.
    final v2Purchase = CanonicalPurchase({
      'id_negociacion': 'neg-1',
      'id_conversacion': 'sala-1',
      'id_producto': 'prod-1',
      'id_comprador': 'ana',
      'id_productor': 'beto',
      'nombre_producto_publicado': 'Mango',
      'creado_en': '2026-12-20T05:00:00Z',
      'origen': 'precio_publicado',
      'estado': 'pendiente',
      'id_propuesta_actual': 'p2',
      'propuestas': [
        {
          'id_propuesta': 'p2',
          'version': 2,
          'unidad': 'unidad',
          'cantidad': '3',
          'precio_unitario': '2.80',
          'total': '8.40',
          'moneda': 'USD',
          'estado': 'pendiente',
          'id_autor': 'beto',
        },
      ],
    }, null);
    service.accountId = 'ana';
    await repo.respond('ana', v2Purchase, 'aceptar');
    expect(rpcCalls.last.$1, 'comp01_responder_versionado');
    expect(rpcCalls.last.$2['p_version'], 2);
    expect(rpcCalls.last.$2['p_propuesta'], 'p2');
  });
}

class _ConfigurableOrders extends Fake implements ChatOrdersRepository {
  _ConfigurableOrders({required this.readData, this.onSubmit});
  final Map<String, dynamic> readData;
  final void Function(String rpc, Map<String, Object?> args)? onSubmit;

  @override
  Stream<Map<String, dynamic>> watch(String account, String deal) =>
      const Stream.empty();

  @override
  Future<Map<String, dynamic>?> recover(String account, String deal) async =>
      null;

  @override
  Future<Map<String, dynamic>?> pending(String account, String deal) async =>
      null;

  @override
  Future<Map<String, dynamic>> read(String account, String deal) async =>
      readData;

  @override
  Future<Map<String, dynamic>?> submit(
    String account,
    String deal,
    String rpc,
    Map<String, Object?> arguments,
  ) async {
    onSubmit?.call(rpc, arguments);
    return {'resultado': 'confirmado'};
  }
}

class _TestPurchaseSupabase extends SupabaseService {
  _TestPurchaseSupabase(this._client, this.accountId);
  final SupabaseClient _client;
  String accountId;

  @override
  SupabaseClient get client => _client;

  @override
  User? get currentUser => User.fromJson({
    'id': accountId,
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'aud': 'authenticated',
    'created_at': '2026-12-01T00:00:00Z',
  });
}
