import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/admin/data/repositories/admin_products_repository.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_products_service.dart';
import 'package:proyecto_agro/features/admin/presentation/viewmodels/admin_products_viewmodel.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_products_view.dart';

class FakeProducts extends AdminProductsService {
  FakeProducts() : super(SupabaseService());
  bool fail = false;
  int requests = 0;
  int lastOffset = -1;
  String? lastPhase;
  @override
  Future<Map<String, dynamic>> fetch({
    required String query,
    required int? category,
    required String? phase,
    required bool? visible,
    required int offset,
    required int limit,
  }) async {
    requests++;
    lastOffset = offset;
    lastPhase = phase;
    if (fail) throw StateError('error');
    return {
      'total': 26,
      'contadores': {
        'Preventa': 8,
        'Venta directa': 7,
        'Canales alternativos': 6,
        'Aprovechamiento orgánico': 5,
      },
      'categorias': [
        {'id': 1, 'nombre': 'Frutas'},
      ],
      'productos': [
        for (final p in AdminProductsViewModel.phases)
          {
            'id': p,
            'nombre': 'Producto $p',
            'productor': 'Ana Productora',
            'categoria': 'Frutas',
            'fase': p,
            'cantidad': 2,
            'unidad': 'kg',
            'precio': p == 'Aprovechamiento orgánico' ? null : 3,
            'visible': p != 'Aprovechamiento orgánico',
            'fotos': <String>[],
            'registro': '2026-01-01T00:00:00Z',
          },
      ],
    };
  }
}

void main() {
  test('paginación y filtro consultan el repositorio', () async {
    final service = FakeProducts();
    final model = AdminProductsViewModel(AdminProductsRepository(service));
    await model.load();
    expect(model.page!.counts['Preventa'], 8);
    expect(model.page!.products.length, 4);
    await model.next();
    expect(service.lastOffset, 25);
    model.phase = 'Venta directa';
    await model.load(reset: true);
    expect(service.lastOffset, 0);
    expect(service.lastPhase, 'Venta directa');
    service.fail = true;
    await model.load();
    expect(model.error, true);
    model.dispose();
  });
  testWidgets(
    'lista fases y detalle sin acciones comerciales en pantalla pequeña',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final model = AdminProductsViewModel(
        AdminProductsRepository(FakeProducts()),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 700),
              textScaler: TextScaler.linear(1.2),
            ),
            child: Scaffold(
              appBar: AppBar(title: const Text('Agro+ Administración')),
              body: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => AdminProductsView(viewModel: model),
                ),
              ),
              bottomNavigationBar: const SafeArea(
                child: Text('Pestañas administrativas'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Preventa: 8'), findsOneWidget);
      final product = find
          .text('Producto Aprovechamiento orgánico')
          .hitTestable();
      await tester.scrollUntilVisible(
        product,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(product);
      await tester.pumpAndSettle();
      expect(find.text('Detalle de publicación'), findsOneWidget);
      expect(find.text('Agro+ Administración'), findsNothing);
      expect(find.text('Pestañas administrativas'), findsNothing);
      await tester.scrollUntilVisible(
        find.textContaining('fuera del catálogo'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('fuera del catálogo'), findsOneWidget);
      expect(find.text('Comprar'), findsNothing);
      expect(find.text('Editar'), findsNothing);
      expect(find.text('Eliminar'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      expect(find.text('Detalle de publicación'), findsNothing);
      expect(find.text('Agro+ Administración'), findsOneWidget);
      expect(find.text('Pestañas administrativas'), findsOneWidget);
      expect(product, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      model.dispose();
    },
  );
  test(
    'deduplica consultas administrativas simultaneas sin cachear respuestas',
    () async {
      final service = FakeProducts();
      final model = AdminProductsViewModel(AdminProductsRepository(service));
      addTearDown(model.dispose);
      await Future.wait([model.load(), model.load()]);
      expect(service.requests, 1);
      await model.load();
      expect(service.requests, 2);
    },
  );
}
