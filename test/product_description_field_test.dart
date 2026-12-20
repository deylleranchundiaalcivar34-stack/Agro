import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_description_field.dart';

void main() {
  testWidgets('sugerencia separada, respuesta tardía y aceptación explícita', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final pending = Completer<String>();
    var calls = 0;
    Future<void> show(String? identity) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProductDescriptionField(
              controller: controller,
              identity: identity,
              generate: () {
                calls++;
                return pending.future;
              },
            ),
          ),
        ),
      ),
    );
    await show(null);
    expect(calls, 0);
    await show('18:Banano');
    expect(calls, 1);
    controller.text = 'Mi descripción';
    pending.complete('Sugerencia verificable');
    await tester.pumpAndSettle();
    expect(controller.text, 'Mi descripción');
    final apply = find.widgetWithText(TextButton, 'Usar descripción');
    expect(tester.widget<TextButton>(apply).onPressed, isNull);
    controller.clear();
    await tester.pump();
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    expect(controller.text, 'Sugerencia verificable');
    controller.clear();
    await tester.pump();
    expect(calls, 1); // borrar no provoca llamadas automáticas
    await show(null);
    await show('18:Banano');
    await tester.pumpAndSettle();
    expect(calls, 1); // reutiliza la sugerencia sin consumir cuota
    await tester.ensureVisible(find.text('Descartar sugerencia'));
    await tester.tap(find.text('Descartar sugerencia'));
    await tester.pumpAndSettle();
    await show(null);
    await show('18:Banano');
    await tester.pumpAndSettle();
    expect(find.text('Descartar sugerencia'), findsNothing);
    expect(calls, 1); // no reaparece ni vuelve a consultar tras descartarla
  });
  testWidgets('fallo no bloquea texto manual y respuesta obsoleta se ignora', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final pending = Completer<String>();
    Future<void> show(String? identity) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProductDescriptionField(
              controller: controller,
              identity: identity,
              generate: () => pending.future,
            ),
          ),
        ),
      ),
    );
    await show('18:Mora');
    await show(null);
    pending.complete('Respuesta anterior');
    await tester.pumpAndSettle();
    expect(find.text('Respuesta anterior'), findsNothing);
    expect(controller.text, isEmpty);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProductDescriptionField(
            controller: controller,
            identity: '18:Banano',
            generate: () async => throw StateError('Cuota agotada'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Puedes escribir'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Texto manual');
    expect(controller.text, 'Texto manual');
    expect(tester.takeException(), isNull);
  });
}
