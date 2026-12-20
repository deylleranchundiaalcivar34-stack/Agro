import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/commercial_terms_dialog.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';

void main() {
  for (final unit in [ProductUnit.kg, ProductUnit.unidad]) {
    testWidgets('contraoferta ${unit.name}: total vivo, límites y teclado', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      Map<String, String>? result;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showCommercialTermsSheet(
                    context,
                    name: 'Producto agrícola',
                    unit: unit,
                    quantity: '2',
                    price: '3',
                    counter: true,
                    publishedPrice: '3',
                    allowMessage: unit == ProductUnit.kg,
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
      final fields = find.byType(TextFormField);
      expect(find.text('Total propuesto: 6.00 USD'), findsOneWidget);
      await tester.enterText(fields.at(1), '4,125');
      await tester.pumpAndSettle();
      expect(find.text('Total propuesto: 8.25 USD'), findsOneWidget);
      final submit = find.widgetWithText(FilledButton, 'Enviar propuesta');
      await tester.enterText(fields.first, '1,5');
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(submit).onPressed,
        unit == ProductUnit.unidad ? isNull : isNotNull,
      );
      await tester.enterText(fields.at(1), '0');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.enterText(fields.first, '2');
      await tester.enterText(fields.at(1), '4,125');
      await tester.pumpAndSettle();
      expect(tester.getRect(submit).bottom, lessThanOrEqualTo(440));
      if (unit == ProductUnit.kg) {
        await tester.enterText(fields.at(2), 'Entrega a coordinar');
      }
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(result, {
        'p_cantidad': '2',
        'p_precio': '4.125',
        if (unit == ProductUnit.kg) 'p_observacion': 'Entrega a coordinar',
      });
      expect(tester.takeException(), isNull);
    });
  }
}
