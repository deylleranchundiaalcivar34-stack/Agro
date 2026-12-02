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
    expect(find.text('Descripción: Producto maduro'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Compostaje'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Abono'), findsOneWidget);
    expect(find.text('Compostaje'), findsOneWidget);
    expect(find.textContaining('Precio:'), findsNothing);
    expect(find.text('Visibilidad comercial: Oculto'), findsOneWidget);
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
      expect(find.text('Descripción: Cosecha de mañana'), findsOneWidget);
      row = {...row, 'descripcion': '  '};
      await tester.pumpWidget(
        MaterialApp(
          home: AdminProductDetailView(product: AdminProduct.fromMap(row)),
        ),
      );
      expect(find.textContaining('Descripción:'), findsNothing);
    },
  );
}
