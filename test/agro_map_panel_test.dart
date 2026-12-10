import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/agro_map_panel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/visit_duration_selector.dart';

void main() {
  testWidgets(
    'panel conserva el controlador al minimizar y limita el mapa al 50%',
    (tester) async {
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
                      onPressed: () {},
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
      expect(find.text('Guardar borrador').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Paradas'));
      await tester.pumpAndSettle();
      expect(controller.size, closeTo(.5, .001));
      await tester.tap(find.text('Paradas'));
      await tester.pumpAndSettle();
      expect(controller.isAttached, isTrue);
      expect(controller.size, lessThan(.15));
      await tester.tap(find.text('Paradas'));
      await tester.pumpAndSettle();
      expect(controller.size, greaterThan(.15));
      await tester.drag(find.text('Paradas'), const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(controller.size, lessThanOrEqualTo(.5));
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
