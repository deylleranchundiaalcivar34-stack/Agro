import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/features/products/data/models/commercial_period_preview.dart';
import 'package:proyecto_agro/features/products/data/models/product_initial_phase.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/commercial_period_hint.dart';

import 'package:proyecto_agro/core/network/supabase_service.dart';

import 'product_delete_test.dart' show DeleteTestSupabase;

class _PreviewViewModel extends ProductsViewModel {
  _PreviewViewModel(this.read)
    : super(
        productsRepository: ProductsRepository(
          supabaseService: SupabaseService(),
        ),
      );
  final Future<CommercialPeriodPreview?> Function(int) read;
  @override
  Future<CommercialPeriodPreview?> previewCommercialPeriod(
    int categoryId, {
    int? referenceId,
  }) => read(categoryId);
}

void main() {
  const response = {
    'hoy': '2026-12-21',
    'dias_venta_directa': 15,
    'dias_canales_alternativos': 7,
  };

  test('calendario civil, cero días, ausencia de regla y datos inválidos', () {
    final policy = CommercialPeriodPreview.fromJson(response);
    expect(policy.reviewDate(policy.today), DateTime.utc(2027, 1, 5));
    expect(policy.alternativeChannelsDays, 7);
    expect(policy.reviewDate(null), isNull);
    expect(
      CommercialPeriodPreview.fromJson({
        ...response,
        'dias_venta_directa': 2147483647,
      }).reviewDate(policy.today),
      isNull,
    );
    expect(
      CommercialPeriodPreview.fromJson({...response, 'dias_venta_directa': 0})
          .reviewDate(policy.today),
      DateTime.utc(2026, 12, 21),
    );
    expect(
      CommercialPeriodPreview.fromJson({
        ...response,
        'dias_venta_directa': null,
      }).reviewDate(policy.today),
      isNull,
    );
    expect(
      () => CommercialPeriodPreview.fromJson({
        ...response,
        'dias_venta_directa': -1,
      }),
      throwsFormatException,
    );
  });

  for (final deployed in [true, false]) {
    test(
      'referencia inicial y compatibilidad con servidor: $deployed',
      () async {
        Map<String, dynamic>? inserted;
        final client = SupabaseClient(
          'https://example.supabase.co',
          'test',
          httpClient: MockClient((request) async {
            final endpoint = request.url.pathSegments.last;
            Object body = [];
            if (endpoint == 'usuarios') {
              body = {
                'id_usuario': 'owner',
                'tipos_usuario': {'nombre_tipo': 'producer'},
              };
            } else if (endpoint == 'agro_previsualizar_plazo_comercial') {
              expect(jsonDecode(request.body), {
                'p_categoria': 1,
                'p_referencia': 12,
              });
              if (!deployed) {
                return http.Response(
                  jsonEncode({'code': 'PGRST202', 'message': 'RPC ausente'}),
                  404,
                  request: request,
                );
              }
              body = response;
            } else if (endpoint == 'fases_comercializacion') {
              body = {'id_fase': 1};
            } else if (endpoint == 'productos' && request.method == 'POST') {
              inserted = jsonDecode(request.body) as Map<String, dynamic>;
              body = {'id_producto': 'new'};
            }
            return http.Response(jsonEncode(body), 200, request: request);
          }),
        );
        addTearDown(client.dispose);
        final repository = ProductsRepository(
          supabaseService: DeleteTestSupabase(client),
        );
        expect(
          await repository.createPreorderProduct(
            initialPhase: ProductInitialPhase.directSale,
            name: 'Mora',
            categoryId: 1,
            quantity: 5,
            price: 2,
            unit: ProductUnit.kg,
            commercialReferenceId: 12,
          ),
          'new',
        );
        expect(inserted!.containsKey('referencia_plazo_comercial'), deployed);
        if (deployed) expect(inserted!['referencia_plazo_comercial'], 12);
      },
    );
  }

  testWidgets('plazo compacto, preventa y respuesta anterior descartada', (
    tester,
  ) async {
    final slow = Completer<CommercialPeriodPreview?>();
    final vm = _PreviewViewModel(
      (category) async => category == 2
          ? slow.future
          : CommercialPeriodPreview.fromJson(response),
    );
    addTearDown(vm.dispose);
    Future<void> show(
      int category, {
      bool presale = false,
      DateTime? harvest,
    }) => tester.pumpWidget(
      ChangeNotifierProvider<ProductsViewModel>.value(
        value: vm,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: CommercialPeriodHint(
                categoryId: category,
                presale: presale,
                estimatedHarvest: harvest,
              ),
            ),
          ),
        ),
      ),
    );
    await show(1);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Venta directa: 15 días · Alternativos: 7 días'),
      findsOneWidget,
    );
    expect(find.textContaining('05/01/2027'), findsOneWidget);
    await show(1, presale: true, harvest: DateTime(2026, 12, 25));
    await tester.pumpAndSettle();
    expect(find.textContaining('09/01/2027'), findsOneWidget);
    expect(
      find.textContaining('El conteo inicia al pasar a Venta directa.'),
      findsOneWidget,
    );
    await show(2);
    await tester.pump();
    expect(find.textContaining('Consultando plazo comercial'), findsOneWidget);
    expect(find.textContaining('09/01/2027'), findsNothing);
    await show(3);
    await tester.pumpAndSettle();
    slow.complete(
      CommercialPeriodPreview.fromJson({
        ...response,
        'dias_venta_directa': 120,
      }),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('120 días'), findsNothing);
    expect(find.textContaining('No indica caducidad'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sin conexión no inventa un plazo efectivo', (tester) async {
    final vm = _PreviewViewModel((_) async => throw StateError('offline'));
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<ProductsViewModel>.value(
        value: vm,
        child: const MaterialApp(
          home: Scaffold(
            body: CommercialPeriodHint(categoryId: 1, presale: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('pendiente de consultar'), findsOneWidget);
    expect(find.textContaining('15 días'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
