import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/constants/app_colors.dart';
import 'package:proyecto_agro/core/theme/app_theme.dart';
import 'package:proyecto_agro/core/widgets/agro_page_app_bar.dart';

void main() {
  testWidgets('filtros seleccionados deshabilitados siguen siendo legibles', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(
          body: Column(
            children: [
              FilterChip(
                label: Text('Filtro pausado'),
                selected: true,
                onSelected: null,
              ),
              ChoiceChip(
                label: Text('Opción pausada'),
                selected: true,
                onSelected: null,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in ['Filtro pausado', 'Opción pausada']) {
      final text = tester.widget<RichText>(
        find.descendant(of: find.text(label), matching: find.byType(RichText)),
      );
      expect(text.text.style?.color, AppColors.textSecondary);
    }
  });
  for (final filter in [true, false]) {
    testWidgets('contraste de filtro nativo seleccionado; FilterChip=$filter', (
      tester,
    ) async {
      var selected = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, update) {
                void select(bool value) => update(() => selected = value);
                return filter
                    ? FilterChip(
                        label: const Text('Pendientes'),
                        selected: selected,
                        onSelected: select,
                      )
                    : ChoiceChip(
                        label: const Text('Pendientes'),
                        selected: selected,
                        onSelected: select,
                      );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Color? textColor() => tester
          .widget<RichText>(
            find.descendant(
              of: find.text('Pendientes'),
              matching: find.byType(RichText),
            ),
          )
          .text
          .style
          ?.color;
      expect(textColor(), AppColors.primaryDark);
      await tester.tap(find.text('Pendientes'));
      await tester.pumpAndSettle();
      expect(textColor(), AppColors.surface);
      await tester.tap(find.text('Pendientes'));
      await tester.pumpAndSettle();
      expect(textColor(), AppColors.primaryDark);
    });
  }

  for (final neutral in [false, true]) {
    testWidgets('encabezado estable al desplazar, neutral=$neutral', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            appBar: AgroPageAppBar(
              title: 'Productos',
              neutral: neutral,
              showBackButton: false,
            ),
            body: ListView.builder(
              controller: controller,
              itemCount: 100,
              itemBuilder: (_, i) => ListTile(title: Text('Publicación $i')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Material header() => tester.widget<Material>(
        find
            .descendant(
              of: find.byType(AppBar),
              matching: find.byType(Material),
            )
            .first,
      );
      final color = header().color;
      controller.jumpTo(400);
      await tester.pumpAndSettle();
      expect(
        header().elevation,
        0,
        reason: 'El scroll no debe añadir sombra al encabezado plano',
      );
      expect(header().color, color);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Publicación 99'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
