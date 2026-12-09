import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/canonical_purchase_dialog.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/purchase_amount_format.dart';

void main() {
  test('el importe muestra de dos a cuatro decimales significativos', () {
    expect(formatPurchaseAmount('5'), '5.00');
    expect(formatPurchaseAmount('5.1000'), '5.10');
    expect(formatPurchaseAmount('5.1230'), '5.123');
    expect(formatPurchaseAmount('5.1234'), '5.1234');
  });

  testWidgets(
    'actualiza el total y valida la cantidad con el teclado visible',
    (tester) async {
      final view = tester.view;
      view.devicePixelRatio = 1;
      view.physicalSize = const Size(320, 580);
      addTearDown(view.resetDevicePixelRatio);
      addTearDown(view.resetPhysicalSize);
      addTearDown(view.resetViewInsets);
      final input = find.byType(TextFormField);
      final submit = find.widgetWithText(FilledButton, 'Enviar solicitud');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<String>(
                  context: context,
                  builder: (_) => const CanonicalPurchaseDialog(
                    product: AgriculturalProduct(
                      id: 'mango',
                      producerId: 'producer',
                      categoryId: 1,
                      phaseId: 1,
                      name: 'Mango',
                      availableQuantity: 4,
                      unitPrice: 3.125,
                      isPublished: true,
                      categoryName: 'Frutas',
                      phaseName: 'Venta directa',
                      unit: ProductUnit.kg,
                    ),
                    price: '3.1250',
                  ),
                ),
                child: const Text('Abrir compra'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir compra'));
      await tester.pumpAndSettle();
      expect(find.text('Disponible: 4 kg'), findsOneWidget);
      expect(find.text('Precio unitario: 3.125 USD / kg'), findsOneWidget);
      expect(find.text('3.13 USD'), findsOneWidget);

      view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.enterText(input, '2,5');
      await tester.pumpAndSettle();
      expect(find.text('7.81 USD'), findsOneWidget);
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
      await tester.enterText(input, '5');
      await tester.pumpAndSettle();
      expect(
        find.text('La cantidad supera la disponibilidad.'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.enterText(input, '0');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      expect(tester.getRect(submit).bottom, lessThan(320));
      expect(tester.takeException(), isNull);
    },
  );
}
