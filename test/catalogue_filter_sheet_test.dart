import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/products/data/models/product_phase.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/catalogue_filter_sheet.dart';

void main() {
  testWidgets(
    'borrador, limpiar y cancelar no cambian los filtros originales',
    (tester) async {
      const original = (
        category: 'Frutas',
        phase: ProductPhase.presale,
        visibility: false,
      );
      CatalogueFilters? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showModalBottomSheet<CatalogueFilters>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => const CatalogueFilterSheet(
                      initial: original,
                      categories: ['Frutas', 'Hortalizas'],
                      mine: true,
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
      await tester.tap(find.text('Limpiar'));
      await tester.tap(find.byTooltip('Cancelar filtros'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ListTile>(find.widgetWithText(ListTile, 'Preventa'))
            .selected,
        isTrue,
      );
      await tester.tap(find.text('Limpiar'));
      await tester.tap(find.text('Mostrar resultados'));
      await tester.pumpAndSettle();
      expect(result, (category: null, phase: null, visibility: null));
    },
  );

  testWidgets(
    'categorías reales desplazables en móvil pequeño y texto grande',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      CatalogueFilters? result;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.8)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showModalBottomSheet<CatalogueFilters>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (_) => CatalogueFilterSheet(
                      initial: (
                        category: null,
                        phase: ProductPhase.directSale,
                        visibility: true,
                      ),
                      categories: List.generate(
                        30,
                        (i) => 'Categoría agrícola $i',
                      ),
                      categoriesOnly: true,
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
      final last = find.widgetWithText(ListTile, 'Categoría agrícola 29');
      await tester.ensureVisible(last);
      await tester.tap(last);
      await tester.tap(find.text('Mostrar resultados'));
      await tester.pumpAndSettle();
      expect(result, (
        category: 'Categoría agrícola 29',
        phase: ProductPhase.directSale,
        visibility: true,
      ));
      expect(tester.takeException(), isNull);
    },
  );
}
