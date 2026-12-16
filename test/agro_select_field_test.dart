import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/widgets/agro_select_field.dart';

void main() {
  testWidgets(
    'cerrar conserva la opción y se puede seleccionar el valor nulo',
    (tester) async {
      String? category = 'frutas';
      final changes = <String?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return AgroSelectField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Categoría'),
                  options: const [
                    AgroSelectOption(null, 'Todas'),
                    AgroSelectOption('frutas', 'Frutas'),
                  ],
                  onChanged: (choice) {
                    changes.add(choice);
                    setState(() => category = choice);
                  },
                );
              },
            ),
          ),
        ),
      );
      final field = find.byType(AgroSelectField<String>);
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(find.text('Todas'), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar opciones'));
      await tester.pumpAndSettle();
      expect(changes, isEmpty);

      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todas'));
      await tester.pumpAndSettle();
      expect(changes, [null]);
      expect(find.text('Todas'), findsOneWidget);
    },
  );

  testWidgets('buscar en una lista larga encuentra nombres con tilde', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const label = 'Bolívar y comunidades agrícolas de los alrededores';
    String? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: AgroSelectField<String>(
              decoration: const InputDecoration(labelText: 'Provincia'),
              options: List.generate(
                12,
                (index) => AgroSelectOption('$index', 'Zona $index'),
              )..add(const AgroSelectOption('bolivar', label)),
              onChanged: (choice) => chosen = choice,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(AgroSelectField<String>));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'bolivar');
    await tester.pumpAndSettle();
    expect(find.text('Zona 0'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, label));
    await tester.pumpAndSettle();
    expect(chosen, 'bolivar');
    expect(find.text(label), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
