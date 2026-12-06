import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/map/data/models/ecuador_administrative_catalog.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/map_filters_sheet.dart';

void main() {
  testWidgets('previsualiza el conteo y aplica los filtros solo al confirmar', (
    tester,
  ) async {
    MapFilters? applied;
    final provinces = Future<List<EcuadorProvince>>.value([]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () async {
                  applied = await showModalBottomSheet<MapFilters>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => MapFiltersSheet(
                      initial: defaultMapFilters,
                      provinces: provinces,
                      categories: const ['Frutas', 'Granos'],
                      hasPosition: true,
                      countResults: (filters) =>
                          filters.category == 'Granos' ? 1 : 3,
                    ),
                  );
                },
                child: const Text('Abrir filtros'),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir filtros'));
    await tester.pumpAndSettle();
    expect(find.text('Ver 3 productores'), findsOneWidget);
    expect(find.text('Cantón / ciudad'), findsNothing);

    await tester.tap(find.text('Granos'));
    await tester.pumpAndSettle();
    expect(applied, isNull);
    expect(find.text('Ver 1 productor'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar filtros'));
    await tester.pumpAndSettle();
    expect(applied, isNull);

    await tester.tap(find.text('Abrir filtros'));
    await tester.pumpAndSettle();
    expect(find.text('Ver 3 productores'), findsOneWidget);
    await tester.tap(find.text('Granos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Limpiar'));
    await tester.pumpAndSettle();
    expect(find.text('Ver 3 productores'), findsOneWidget);
    await tester.tap(find.text('Granos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver 1 productor'));
    await tester.pumpAndSettle();
    expect(applied?.category, 'Granos');
  });
}
