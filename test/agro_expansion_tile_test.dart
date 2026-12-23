import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/widgets/agro_expansion_tile.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'abrir muestra los controles sin deslizar; movimiento reducido=$reduced',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final draft = TextEditingController(text: 'Mensaje conservado');
        addTearDown(draft.dispose);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: child!,
            ),
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      key: const Key('viewport'),
                      child: Column(
                        children: [
                          const SizedBox(height: 450),
                          AgroExpansionTile(
                            title: const Text('Mensaje'),
                            children: [
                              SizedBox(
                                key: const Key('contenido'),
                                height: 180,
                                child: TextField(controller: draft),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(
                    height: 72,
                    child: Center(child: Text('Enviar')),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.tap(find.text('Mensaje'));
        await tester.pumpAndSettle();
        final viewport = tester.getRect(find.byKey(const Key('viewport')));
        final content = tester.getRect(find.byKey(const Key('contenido')));
        expect(content.top, greaterThanOrEqualTo(viewport.top));
        expect(content.bottom, lessThanOrEqualTo(viewport.bottom + 1));
        final tile = tester.widget<ExpansionTile>(find.byType(ExpansionTile));
        expect(tile.shape, const Border());
        expect(tile.collapsedShape, const Border());
        await tester.tap(find.text('Mensaje'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mensaje'));
        await tester.pumpAndSettle();
        expect(find.text('Mensaje conservado'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
