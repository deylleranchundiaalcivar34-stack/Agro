import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/agro_map_panel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/visit_duration_selector.dart';

void main() {
  testWidgets('la expansión se limita al contenido y se adapta cuando cambia', (
    tester,
  ) async {
    final controller = DraggableScrollableController();
    addTearDown(controller.dispose);
    var count = 1;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) {
              update = setState;
              return Stack(
                children: [
                  AgroMapPanel(
                    controller: controller,
                    title: 'Resultados',
                    subtitle: 'Información contextual',
                    slivers: [
                      SliverList.list(
                        children: List.generate(
                          count,
                          (i) =>
                              SizedBox(height: 48, child: Text('Resultado $i')),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.size, lessThan(.2));
    final surface = tester.getRect(
      find
          .descendant(
            of: find.byType(AgroMapPanel),
            matching: find.byType(Material),
          )
          .first,
    );
    final bounds = tester.getRect(find.byType(AgroMapPanel));
    expect(surface.left, greaterThanOrEqualTo(bounds.left + 12));
    expect(surface.right, lessThanOrEqualTo(bounds.right - 12));
    expect(surface.bottom, closeTo(bounds.bottom - 12, .1));
    expect(surface.width, lessThanOrEqualTo(616));
    expect(find.text('Información contextual').hitTestable(), findsOneWidget);
    expect(
      tester
          .widget<DraggableScrollableSheet>(
            find.byType(DraggableScrollableSheet),
          )
          .maxChildSize,
      lessThan(.3),
    );
    update(() => count = 30);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DraggableScrollableSheet>(
            find.byType(DraggableScrollableSheet),
          )
          .maxChildSize,
      .65,
    );
    controller.jumpTo(.65);
    await tester.pumpAndSettle();
    update(() => count = 1);
    await tester.pumpAndSettle();
    expect(controller.size, lessThan(.3));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'panel conserva el controlador al minimizar y limita el mapa al 65%',
    (tester) async {
      var saves = 0;
      final controller = DraggableScrollableController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                AgroMapPanel(
                  controller: controller,
                  title: 'Paradas',
                  slivers: [
                    SliverList.list(
                      children: List.generate(
                        12,
                        (i) => ListTile(title: Text('Parada $i')),
                      ),
                    ),
                  ],
                  footer: Padding(
                    padding: const EdgeInsets.all(8),
                    child: FilledButton(
                      onPressed: () => saves++,
                      child: const Text('Guardar borrador'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.isAttached, isTrue);
      expect(controller.size, lessThan(.2));
      controller.jumpTo(.65);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Guardar borrador'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Guardar borrador').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Guardar borrador'));
      await tester.pumpAndSettle();
      expect(saves, 1);
      final initial = controller.size;
      await tester.tap(find.text('Paradas'));
      await tester.pumpAndSettle();
      expect(controller.size, initial, reason: 'La cabecera no es un botón.');
      final handle = find.byKey(const Key('agro-map-panel-handle'));
      expect(
        find.descendant(of: handle, matching: find.byType(InkWell)),
        findsNothing,
      );
      await tester.drag(handle, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(controller.size, closeTo(.65, .001));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -220));
      await tester.pumpAndSettle();
      expect(controller.size, closeTo(.65, .001));
      await tester.drag(handle, const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(controller.isAttached, isTrue);
      expect(controller.size, lessThan(.15));
      await tester.drag(handle, const Offset(0, -100));
      await tester.pumpAndSettle();
      expect(controller.size, greaterThan(.15));
      final semantics = tester.widget<Semantics>(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.label == 'Desplegar o minimizar Paradas',
        ),
      );
      semantics.properties.onIncrease!();
      await tester.pumpAndSettle();
      expect(controller.size, closeTo(.65, .001));
      Focus.of(tester.element(handle)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(controller.size, lessThan(.65));
      await tester.fling(handle, const Offset(0, -180), 1200);
      await tester.pumpAndSettle();
      expect(controller.size, closeTo(.65, .001));
      await tester.drag(find.text('Paradas'), const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(controller.size, lessThanOrEqualTo(.65));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'duración visual y personalizada mantienen validación de minutos',
    (tester) async {
      var minutes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => VisitDurationSelector(
                value: minutes,
                onChanged: (v) => setState(() => minutes = v),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('20 min'));
      await tester.pump();
      expect(minutes, 20);
      await tester.tap(find.text('Personalizar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '-1');
      await tester.tap(find.text('Aplicar'));
      await tester.pump();
      expect(find.text('Usa entre 0 y 1440 minutos.'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '45');
      await tester.tap(find.text('Aplicar'));
      await tester.pumpAndSettle();
      expect(minutes, 45);
      expect(find.text('45 min · personalizada'), findsOneWidget);
    },
  );
}
