import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/commercial_guidance.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/commercial_guidance_panel.dart';

import 'product_delete_test.dart' show DeleteTestSupabase;

const productId = '00000000-0000-0000-0000-000000000001';
const contextData = {
  'nombre': 'Mora',
  'categoria': 'Frutas',
  'fase': 'venta directa',
  'dias_restantes': 3,
  'fecha_revision': '2027-01-05',
  'plazo_dias': 15,
  'proxima_accion': 'Revisa la comercialización.',
};
AgriculturalProduct product(String phase) => AgriculturalProduct(
  id: productId,
  producerId: 'owner',
  categoryId: 1,
  phaseId: 1,
  name: 'Mora',
  availableQuantity: 5,
  unitPrice: 2,
  isPublished: true,
  categoryName: 'Frutas',
  phaseName: phase,
);

class GuidanceModel extends ProductsViewModel {
  GuidanceModel()
    : super(
        productsRepository: ProductsRepository(
          supabaseService: SupabaseService(),
        ),
      );
  CommercialGuidance? current = CommercialGuidance.fromJson(contextData);
  int requests = 0;
  Future<CommercialGuidance> Function()? answer;
  @override
  Future<CommercialGuidance?> commercialGuidance(String id) async => current;
  @override
  Future<CommercialGuidance> requestCommercialGuidance(String id) {
    requests++;
    return answer!();
  }
}

void main() {
  test('calendario comercial no interpreta fecha superada como caducidad', () {
    expect(CommercialGuidance.fromJson(contextData).countdown, 'Faltan 3 días');
    expect(
      CommercialGuidance.fromJson({...contextData, 'dias_restantes': -1})
          .countdown,
      'Revisión pendiente',
    );
    expect(
      CommercialGuidance.fromJson({...contextData, 'dias_restantes': 0})
          .countdown,
      'Revisión hoy',
    );
    expect(
      CommercialGuidance.fromJson({...contextData, 'dias_restantes': null})
          .countdown,
      contains('Sin fecha'),
    );
    expect(
      () => CommercialGuidance.fromJson({...contextData, 'fase': 'caducado'}),
      throwsFormatException,
    );
    expect(
      () => CommercialGuidance.fromJson(
        contextData,
        recommendations: ['a', 'b', 'c', 'd'],
      ),
      throwsFormatException,
    );
  });
  test('contexto y solicitud Gemini usan solo el identificador y contrato protegido', () async {
    final calls = <http.Request>[];
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test',
      httpClient: MockClient((r) async {
        calls.add(r);
        final body = jsonDecode(r.body);
        final Object response;
        if (r.url.path.endsWith('agro_contexto_revision_comercial')) {
          expect(body, {'p_producto': productId});
          response = contextData;
        } else {
          expect(r.url.path, endsWith('/agro-assistant'));
          expect(body, {
            'operation': 'commercial_guidance',
            'role': 'producer',
            'productId': productId,
          });
          response = {
            'context': contextData,
            'recommendations': ['Revisa tu oferta pública.'],
          };
        }
        return http.Response(
          jsonEncode(response),
          200,
          request: r,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    final repo = ProductsRepository(
      supabaseService: DeleteTestSupabase(client),
    );
    expect((await repo.commercialGuidance(productId))!.remaining, 3);
    expect(
      (await repo.requestCommercialGuidance(productId)).recommendations,
      hasLength(1),
    );
    expect(calls.length, 2);
  });
  test('sin migración no solicita Gemini ni inventa contexto', () async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test',
      httpClient: MockClient(
        (r) async => http.Response(
          '{"code":"PGRST202","message":"RPC ausente"}',
          404,
          request: r,
        ),
      ),
    );
    addTearDown(client.dispose);
    expect(
      await ProductsRepository(supabaseService: DeleteTestSupabase(client))
          .commercialGuidance(productId),
      isNull,
    );
  });
  test('descarta contexto al cambiar de cuenta durante la consulta', () async {
    final waiting = Completer<http.Response>();
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test',
      httpClient: MockClient((r) async {
        final result = await waiting.future;
        return http.Response(result.body, 200, request: r);
      }),
    );
    addTearDown(client.dispose);
    final service = DeleteTestSupabase(client);
    final request = ProductsRepository(supabaseService: service)
        .commercialGuidance(productId);
    final rejected = expectLater(request, throwsStateError);
    service.authenticated = false;
    waiting.complete(http.Response(jsonEncode(contextData), 200));
    await rejected;
  });
  Future<void> show(
    WidgetTester tester,
    GuidanceModel vm,
    AgriculturalProduct p,
  ) => tester.pumpWidget(
    ChangeNotifierProvider<ProductsViewModel>.value(
      value: vm,
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CommercialGuidancePanel(product: p),
          ),
        ),
      ),
    ),
  );
  testWidgets(
    'consulta voluntaria, doble pulsación bloqueada y cuota visible',
    (tester) async {
      final vm = GuidanceModel();
      addTearDown(vm.dispose);
      final waiting = Completer<CommercialGuidance>();
      vm.answer = () => waiting.future;
      await show(tester, vm, product('Venta directa'));
      await tester.pumpAndSettle();
      expect(vm.requests, 0);
      expect(find.textContaining('Faltan 3'), findsOneWidget);
      await tester.tap(find.text('Revisión comercial'));
      await tester.pumpAndSettle();
      final button = find.widgetWithText(TextButton, 'Consultar Gemini');
      await tester.tap(button);
      await tester.pump();
      expect(vm.requests, 1);
      expect(
        tester.widget<TextButton>(find.byType(TextButton)).onPressed,
        isNull,
      );
      waiting.complete(
        CommercialGuidance.fromJson(
          contextData,
          recommendations: ['Revisa tu oferta pública.'],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Revisa tu oferta pública'), findsOneWidget);
      vm.answer = () =>
          Future.error(FunctionException(status: 429, details: 'quota'));
      await tester.tap(find.text('Actualizar orientación'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Cuota de Gemini'), findsOneWidget);
      expect(vm.requests, 2);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('cambiar la fase descarta una recomendación anterior en vuelo', (
    tester,
  ) async {
    final vm = GuidanceModel();
    addTearDown(vm.dispose);
    final waiting = Completer<CommercialGuidance>();
    vm.answer = () => waiting.future;
    await show(tester, vm, product('Venta directa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisión comercial'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Consultar Gemini'));
    await tester.pump();
    vm.current = CommercialGuidance.fromJson({
      ...contextData,
      'fase': 'canales alternativos',
    });
    await show(tester, vm, product('Canales alternativos'));
    await tester.pumpAndSettle();
    waiting.complete(
      CommercialGuidance.fromJson(
        contextData,
        recommendations: ['Texto anterior'],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Texto anterior'), findsNothing);
    expect(find.textContaining('Canales alternativos'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('sin RPC no agrega paneles ni solicitudes Gemini', (
    tester,
  ) async {
    final vm = GuidanceModel()..current = null;
    addTearDown(vm.dispose);
    await show(tester, vm, product('Preventa'));
    await tester.pumpAndSettle();
    expect(find.text('Revisión comercial'), findsNothing);
    expect(vm.requests, 0);
  });
}
