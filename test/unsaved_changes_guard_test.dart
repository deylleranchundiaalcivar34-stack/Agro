import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/widgets/unsaved_changes_guard.dart';

void main() {
  testWidgets(
    'flecha y Atrás protegen cambios; guardado bloquea salida y éxito no pregunta',
    (tester) async {
      var dirty = true, busy = false;
      final guard = GlobalKey<UnsavedChangesGuardState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => UnsavedChangesGuard(
                      key: guard,
                      isDirty: () => dirty,
                      isBusy: () => busy,
                      builder: (c, back) => Scaffold(
                        appBar: AppBar(
                          leading: IconButton(
                            onPressed: back,
                            icon: const Icon(Icons.arrow_back),
                          ),
                        ),
                        body: const Text('Formulario'),
                      ),
                    ),
                  ),
                ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('¿Descartar cambios?'), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('¿Descartar cambios?'), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();
      busy = true;
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('¿Descartar cambios?'), findsNothing);
      expect(find.text('Formulario'), findsOneWidget);
      guard.currentState!.leave(saved: true);
      await tester.pumpAndSettle();
      expect(find.text('Formulario'), findsNothing);
      dirty = false;
    },
  );
}
