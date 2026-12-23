import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_offer_preview.dart';

void main() {
  test('precio obligatorio positivo, cuatro decimales y límite comercial', () {
    for (final value in [
      '',
      '0',
      '-1',
      'NaN',
      'Infinity',
      '2.12345',
      '100000000',
      '1,2.3',
    ]) {
      expect(
        ProductOfferPreview.validatePrice(value),
        isNotNull,
        reason: value,
      );
    }
    for (final value in ['0,0001', '2.1234', '99999999.99', '2,00']) {
      expect(ProductOfferPreview.validatePrice(value), isNull, reason: value);
    }
    expect(
      ProductOfferPreview.priceLabel(ProductUnit.lb),
      'Precio por libra (USD)',
    );
    expect(
      ProductOfferPreview.priceLabel(ProductUnit.unidad),
      'Precio por unidad (USD)',
    );
  });
  testWidgets('total decimal, actualización y preventa sin inventar saldo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final quantity = TextEditingController(text: '5');
    final price = TextEditingController(text: '2,00');
    addTearDown(quantity.dispose);
    addTearDown(price.dispose);
    Future<void> show(ProductUnit? unit, {bool presale = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
              child: Scaffold(
                body: ProductOfferPreview(
                  quantity: quantity,
                  price: price,
                  unit: unit,
                  presale: presale,
                ),
              ),
            ),
          ),
        );
    await show(ProductUnit.kg);
    expect(find.textContaining('5 kg disponibles · \$2,00/kg'), findsOneWidget);
    expect(
      find.textContaining('Valor estimado del lote: \$10,00'),
      findsOneWidget,
    );
    quantity.text = '0,25';
    price.text = '2.1234';
    await tester.pump();
    expect(find.textContaining('\$0,53'), findsOneWidget);
    expect(find.textContaining('\$2,1234/kg'), findsOneWidget);
    await show(ProductUnit.unidad);
    expect(find.textContaining('Valor estimado'), findsNothing);
    quantity.text = '5';
    await show(ProductUnit.kg, presale: true);
    expect(find.textContaining('5 kg estimados'), findsOneWidget);
    price.text = '0';
    await tester.pump();
    expect(find.textContaining('Valor estimado'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
