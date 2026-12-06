import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_product.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_product_detail_view.dart';

void main() {
  test('visibilidad nula no se interpreta como publicada', () {
    final product = AdminProduct.fromMap({
      'id': '1',
      'fase': 'Preventa',
      'visible': null,
      'fotos': ['https://example.test/foto.jpg'],
    });
    expect(product.visible, isNull);
    expect(product.visibility, 'Visibilidad no disponible');
    expect(product.photos.single, 'https://example.test/foto.jpg');
  });
  testWidgets('orgánico separa descripción y recomendaciones sin precio', (
    tester,
  ) async {
    final row = <String, dynamic>{
      'id': '1',
      'nombre': 'Piña',
      'productor': 'Ana',
      'categoria': 'Frutas',
      'fase': 'Aprovechamiento orgánico',
      'cantidad': 1,
      'visible': false,
      'descripcion': 'Producto maduro',
      'precio': 10,
      'fotos': <String>[],
      'recomendaciones': [
        {'titulo': 'Abono', 'descripcion': 'Separar material'},
        {'titulo': 'Compostaje', 'descripcion': 'Mezclar restos'},
      ],
    };
    await tester.pumpWidget(
      MaterialApp(
        home: AdminProductDetailView(product: AdminProduct.fromMap(row)),
      ),
    );
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Producto maduro'),
      150,
      scrollable: scrollable,
    );
    expect(find.text('Descripción'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Información administrativa'),
      150,
      scrollable: scrollable,
    );
    expect(find.text('Visibilidad'), findsOneWidget);
    expect(find.text('Oculto'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Compostaje'),
      150,
      scrollable: scrollable,
    );
    expect(find.text('Abono'), findsOneWidget);
    expect(find.text('Compostaje'), findsOneWidget);
    expect(find.text('Precio'), findsNothing);
  });
  testWidgets('precio, cantidad y fechas corresponden al registro', (
    tester,
  ) async {
    final product = AdminProduct.fromMap({
      'id': '1',
      'nombre': 'Aguacate',
      'productor': 'Productora de prueba',
      'categoria': 'Frutas',
      'fase': 'Preventa',
      'cantidad': 10,
      'unidad': 'kg',
      'precio': 2,
      'visible': true,
      'cosecha': '2026-12-31',
      'registro': '2026-12-02T12:00:00Z',
    });
    await tester.pumpWidget(
      MaterialApp(home: AdminProductDetailView(product: product)),
    );
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Cantidad disponible'),
      140,
      scrollable: scrollable,
    );
    expect(find.text('\$2.00'), findsOneWidget);
    expect(find.text('por kg'), findsOneWidget);
    expect(find.text('10'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('31/12/2026'),
      140,
      scrollable: scrollable,
    );
    expect(find.text('Fecha estimada de cosecha'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('02/12/2026'),
      140,
      scrollable: scrollable,
    );
    expect(find.text('Productor responsable'), findsWidgets);
    expect(find.text('Información administrativa'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'detalle administrativo muestra descripción real y oculta texto vacío',
    (tester) async {
      Map<String, dynamic> row = {
        'id': '1',
        'nombre': 'Piña',
        'productor': 'Ana',
        'categoria': 'Frutas',
        'fase': 'Preventa',
        'cantidad': 1,
        'visible': true,
        'descripcion': 'Cosecha de mañana',
        'fotos': <String>[],
      };
      await tester.pumpWidget(
        MaterialApp(
          home: AdminProductDetailView(product: AdminProduct.fromMap(row)),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Cosecha de mañana'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Descripción'), findsOneWidget);
      row = {...row, 'descripcion': '  '};
      await tester.pumpWidget(
        MaterialApp(
          home: AdminProductDetailView(product: AdminProduct.fromMap(row)),
        ),
      );
      expect(find.text('Descripción'), findsNothing);
    },
  );
}
