import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/widgets/agro_feedback.dart';

void main() {
  testWidgets('último aviso reemplaza al anterior sin cola de SnackBars', (
    tester,
  ) async {
    late BuildContext page;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              page = c;
              return const Text('Inicio');
            },
          ),
        ),
      ),
    );
    final messenger = ScaffoldMessenger.of(page);
    messenger.showAgroSnackBar(
      AgroSnackBar(
        content: const Text('Primero'),
        kind: AgroFeedbackKind.success,
      ),
    );
    await tester.pumpAndSettle();
    messenger.showAgroSnackBar(
      AgroSnackBar(content: const Text('Último'), kind: AgroFeedbackKind.error),
    );
    await tester.pumpAndSettle();
    expect(find.text('Primero'), findsNothing);
    expect(find.text('Último'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is SnackBar), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is SnackBar), findsNothing);
  });
  testWidgets(
    'cuatro severidades, texto accesible y movimiento reducido con teclado',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 800),
              disableAnimations: true,
              viewInsets: EdgeInsets.only(bottom: 240),
            ),
            child: Scaffold(
              body: Column(
                children: [
                  for (final kind in AgroFeedbackKind.values)
                    AgroAlert('Estado ${kind.name}', kind: kind),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.byType(AgroAlert), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    },
  );
}
