import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/chat/data/models/unified_chat.dart';
import 'package:proyecto_agro/features/chat/data/repositories/chat_orders_repository.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/chat_order_section.dart';
import 'package:proyecto_agro/features/products/data/models/direct_purchase.dart';

CommercialNegotiation _deal(String origin) => CommercialNegotiation.fromMap({
  'id_negociacion': 'acuerdo',
  'id_producto': 'mango',
  'id_conversacion': 'sala',
  'origen': origin,
  'estado': 'aceptada',
  'id_propuesta_actual': 'propuesta',
  'propuestas': [
    {
      'id_propuesta': 'propuesta',
      'version': 1,
      'unidad': 'kg',
      'cantidad': '2',
      'precio_unitario': '3.1234',
      'total': '6.25',
      'moneda': 'USD',
      'estado': 'aceptada',
    },
  ],
});

Map<String, dynamic> _order(
  String state,
  int revision,
  List<String> actions, {
  String? stage,
}) => {
  'id_pedido': 'pedido',
  'estado': state,
  'revision': revision,
  'etapa': stage ?? state,
  'nombre': 'Mango',
  'cantidad': 2,
  'unidad': 'kg',
  'precio': 3.1234,
  'total': 6.25,
  'moneda': 'USD',
  'comprometido': state == 'entregado' ? 0 : 2,
  'recuperado': 0,
  'perdido': 0,
  'entregado': state == 'entregado' ? 2 : 0,
  'acciones': actions,
  'eventos': [],
};

class _Projection extends Fake implements ChatOrdersRepository {
  _Projection(this.data);
  Map<String, dynamic> data;
  final changes = StreamController<Map<String, dynamic>>.broadcast();
  final calls = <(String, Map<String, Object?>)>[];
  PostgrestException? failure;

  @override
  Stream<Map<String, dynamic>> watch(String account, String deal) =>
      changes.stream;
  @override
  Future<Map<String, dynamic>> read(String account, String deal) async => data;
  @override
  Future<Map<String, dynamic>?> pending(String a, String d) async => null;
  @override
  Future<Map<String, dynamic>?> recover(String a, String d) async => null;
  @override
  Future<Map<String, dynamic>?> submit(
    String account,
    String deal,
    String rpc,
    Map<String, Object?> arguments,
  ) async {
    calls.add((rpc, arguments));
    if (failure case final error?) throw error;
    if (rpc == 'agro_confirmar_pedido') {
      data = _order('confirmado', 0, ['preparar']);
    }
    return {'id_pedido': 'pedido'};
  }

  void emit(Map<String, dynamic> row) {
    data = row;
    changes.add(row);
  }
}

class _Storage extends Fake implements SharedPreferencesAsync {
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

class _Service extends SupabaseService {
  _Service(this.client);
  @override
  final SupabaseClient client;
  @override
  User get currentUser => User(
    id: 'productor',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '',
  );
}

Future<void> _mount(
  WidgetTester tester,
  _Projection repo,
  String origin, {
  bool readOnly = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ChatOrderSection(
            deal: _deal(origin),
            account: 'productor',
            name: 'Mango',
            readOnly: readOnly,
            repository: repo,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('el indicador de pedidos está deshabilitado por defecto', () {
    expect(ped01Enabled, isFalse);
  });

  for (final origin in ['negociada', 'precio_publicado']) {
    testWidgets('confirma el acuerdo $origin y actualiza la tarjeta', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 550);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Projection({
        'estado_acuerdo': 'aceptada',
        'id_propuesta': 'propuesta',
        'version': 1,
        'acciones': ['confirmar'],
        'libre': 20,
        'libre_estimado': 18,
      });
      addTearDown(repo.changes.close);
      await _mount(tester, repo, origin);
      await tester.tap(find.text('Confirmar pedido'));
      await tester.pumpAndSettle();
      expect(
        find.text('Precio unitario histórico: 3.1234 USD'),
        findsOneWidget,
      );
      expect(find.text('Saldo libre estimado: 18 kg'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(repo.calls.single.$1, 'agro_confirmar_pedido');
      expect(repo.calls.single.$2, {
        'p_negociacion': 'acuerdo',
        'p_propuesta': 'propuesta',
        'p_version': 1,
      });
      expect(find.text('Pedido · Confirmado'), findsOneWidget);
      expect(find.text('Confirmar pedido'), findsNothing);
    });
  }

  testWidgets('proyecta incidencia, reanudación, cancelación y terminal', (
    tester,
  ) async {
    final repo = _Projection(
      _order('con_incidencia', 3, ['reanudar'], stage: 'en_entrega'),
    );
    addTearDown(repo.changes.close);
    await _mount(tester, repo, 'negociada');
    expect(find.text('Etapa alcanzada: En entrega'), findsOneWidget);
    await tester.tap(find.text('Reanudar operación'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.$2['p_revision'], 3);
    repo.emit(
      _order('cancelacion_solicitada', 4, [
        'conciliar_cancelacion',
      ], stage: 'en_entrega'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pedido · Cancelación solicitada'), findsOneWidget);
    expect(find.text('Registrar recuperación apta'), findsOneWidget);
    await tester.tap(find.text('Registrar recuperación apta'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '1');
    await tester.enterText(find.byType(TextFormField).last, 'Apta');
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(repo.calls.last.$2['p_accion'], 'conciliar_cancelacion');
    expect(repo.calls.last.$2['p_recuperada'], '1');
    repo.emit(_order('entregado', 6, []));
    await tester.pumpAndSettle();
    expect(find.text('Pedido · Entregado'), findsOneWidget);
    expect(find.text('Registrar recuperación apta'), findsNothing);
  });

  testWidgets('muestra pendiente y reporta rechazo de stock', (tester) async {
    final repo = _Projection({'estado_acuerdo': 'aceptada', 'acciones': []});
    addTearDown(repo.changes.close);
    await _mount(tester, repo, 'precio_publicado');
    expect(
      find.text('Pendiente de confirmación del productor'),
      findsOneWidget,
    );
    expect(find.text('Confirmar pedido'), findsNothing);
    repo.failure = const PostgrestException(
      message: 'Sin saldo',
      code: '23514',
    );
    repo.emit({
      'estado_acuerdo': 'aceptada',
      'acciones': ['confirmar'],
      'id_propuesta': 'propuesta',
      'version': 1,
      'libre': 2,
      'libre_estimado': 0,
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar pedido'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Revisa el stock disponible'), findsOneWidget);
  });

  test(
    'recupera el mismo UUID y argumentos tras recrear el repositorio',
    () async {
      final storage = _Storage();
      final attempts = <Map<String, dynamic>>[];
      Map<String, Object?>? receipt;
      final client = SupabaseClient(
        'https://prueba.invalid',
        'clave-sintetica',
        httpClient: MockClient((request) async {
          final args = jsonDecode(request.body) as Map<String, dynamic>;
          final isRead = request.url.path.endsWith(
            'agro_consultar_recibo_pedido',
          );
          if (!isRead) {
            expect(storage.values, isNotEmpty);
            attempts.add(args);
            if (attempts.length == 1) {
              throw http.ClientException('Respuesta perdida');
            }
            receipt = {'id_pedido': 'pedido'};
          }
          return http.Response(
            jsonEncode(receipt ?? {'estado_recibo': 'ausente'}),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final service = _Service(client);
      final first = ChatOrdersRepository(service, storage: storage);
      await expectLater(
        first.submit('productor', 'acuerdo', 'agro_operar_pedido', {
          'p_pedido': 'pedido',
          'p_accion': 'preparar',
          'p_revision': 0,
        }),
        throwsA(anything),
      );
      final reopened = ChatOrdersRepository(service, storage: storage);
      expect(await reopened.recover('productor', 'acuerdo'), isNull);
      expect(attempts, hasLength(1));
      expect(await reopened.retry('productor', 'acuerdo'), {
        'id_pedido': 'pedido',
      });
      expect(attempts[1], attempts[0]);
      expect(storage.values, isEmpty);
    },
  );
}
