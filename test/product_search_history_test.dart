import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/products/data/repositories/product_search_history.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_search_field.dart';

void main() {
  late Map<String, List<String>> storage;
  late ProductSearchHistory history;
  setUp(() {
    storage = {};
    history = ProductSearchHistory(
      read: (key) async => storage[key],
      write: (key, items) async {
        storage[key] = List.of(items);
      },
    );
  });

  test(
    'limita, normaliza y deduplica búsquedas confirmadas simultáneas',
    () async {
      await Future.wait(
        List.generate(
          15,
          (i) => history.remember(
            'a',
            ProductSearchScope.catalogue,
            'Producto $i',
          ),
        ),
      );
      final items = await history.remember(
        'a',
        ProductSearchScope.catalogue,
        '  PRODUCTO   10 ',
      );
      expect(items, hasLength(12));
      expect(items.first, 'PRODUCTO 10');
      expect(
        items.where((term) => term.toLowerCase() == 'producto 10'),
        hasLength(1),
      );
      expect(items, isNot(contains('Producto 0')));
      expect(
        await history.remember('a', ProductSearchScope.catalogue, ' '),
        items,
      );
      expect(
        await history.remember('a', ProductSearchScope.catalogue, 'x' * 121),
        items,
      );
    },
  );

  test('aísla cuenta y tipo; permite borrar individualmente y todo sin perder otros datos', () async {
    await history.remember('a', ProductSearchScope.catalogue, 'Mora');
    await history.remember('b', ProductSearchScope.catalogue, 'Papa');
    await history.remember('a', ProductSearchScope.publications, 'Mi lote');
    await history.remember('a', ProductSearchScope.organic, 'Compost');
    expect(await history.load('a', ProductSearchScope.catalogue), ['Mora']);
    await Future.wait([
      history.remove('a', ProductSearchScope.catalogue, 'Mora'),
      history.remember('a', ProductSearchScope.catalogue, 'Tomate'),
    ]);
    expect(await history.load('a', ProductSearchScope.catalogue), ['Tomate']);
    await history.clear('a', ProductSearchScope.catalogue);
    expect(await history.load('a', ProductSearchScope.catalogue), isEmpty);
    expect(await history.load('b', ProductSearchScope.catalogue), ['Papa']);
    expect(await history.load('a', ProductSearchScope.publications), [
      'Mi lote',
    ]);
    expect(await history.load('a', ProductSearchScope.organic), ['Compost']);
    expect(
      await history.remember('', ProductSearchScope.catalogue, 'Anónimo'),
      isEmpty,
    );
    expect(storage.keys, hasLength(4));
  });

  testWidgets(
    'Inicio y Comprar comparten términos; escribir no guarda; seleccionar, eliminar y limpiar funcionan',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final queries = <String>[];
      Future<void> open() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  ProductSearchField(
                    controller: controller,
                    account: 'a',
                    history: history,
                    onSubmitted: queries.add,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open();
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(
        find.text('Tus búsquedas confirmadas aparecerán aquí.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'Mora');
      await tester.pumpAndSettle();
      expect(await history.load('a', ProductSearchScope.catalogue), isEmpty);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(queries, ['Mora']);
      await tester.pumpWidget(const SizedBox());
      controller.clear();
      await open();
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Mora'));
      await tester.pumpAndSettle();
      expect(controller.text, 'Mora');
      expect(queries, ['Mora', 'Mora']);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Eliminar búsqueda Mora'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Mora'), findsNothing);
      expect(await history.load('a', ProductSearchScope.catalogue), isEmpty);
      await tester.enterText(find.byType(TextField), 'Papa');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrar todo'));
      await tester.pumpAndSettle();
      expect(await history.load('a', ProductSearchScope.catalogue), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'un cambio de cuenta descarta lecturas tardías y el texto anterior',
    (tester) async {
      final pending = Completer<List<String>?>();
      var reads = 0;
      history = ProductSearchHistory(
        read: (_) {
          reads++;
          return reads == 1 ? pending.future : Future.value(['Papa de B']);
        },
        write: (_, _) async {},
      );
      final controller = TextEditingController(text: 'Texto de A');
      addTearDown(controller.dispose);
      Future<void> open(String? account) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ProductSearchField(
                controller: controller,
                account: account,
                history: history,
                onSubmitted: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await open('a');
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await open('b');
      expect(controller.text, isEmpty);
      pending.complete(['Término privado de A']);
      await tester.pumpAndSettle();
      expect(find.text('Término privado de A'), findsNothing);
      expect(find.text('Papa de B'), findsOneWidget);
      await open(null);
      await tester.pumpAndSettle();
      expect(find.text('Búsquedas recientes'), findsNothing);
      expect(reads, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'sin cuenta o con almacenamiento fallido la búsqueda sigue disponible',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final queries = <String>[];
      var writes = 0;
      history = ProductSearchHistory(
        read: (_) async => throw StateError('offline'),
        write: (_, _) async {
          writes++;
          throw StateError('full');
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductSearchField(
              controller: controller,
              account: null,
              history: history,
              onSubmitted: queries.add,
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'Mora');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(queries, ['Mora']);
      expect(writes, 0);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductSearchField(
              controller: controller,
              account: 'a',
              history: history,
              onSubmitted: queries.add,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(
        find.text('Historial no disponible. Puedes seguir buscando.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'Papa');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(queries.last, 'Papa');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'historial y teclado se adaptan a pantalla pequeña con texto ampliado',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await history.remember(
        'a',
        ProductSearchScope.publications,
        'Tomates de mi publicación',
      );
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.8)),
            child: child!,
          ),
          home: Scaffold(
            body: ListView(
              children: [
                ProductSearchField(
                  controller: controller,
                  account: 'a',
                  history: history,
                  scope: ProductSearchScope.publications,
                  onSubmitted: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(find.text('Tomates de mi publicación'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
