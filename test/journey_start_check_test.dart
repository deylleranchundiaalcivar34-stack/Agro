import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_start_check.dart';

void main() {
  testWidgets(
    'cerca inicia; lejos exige decisión; GPS admite reintentar o manual',
    (tester) async {
      JourneyStartChoice? result;
      var mode = 0;
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await checkJourneyStart(
                  context,
                  const LatLng(-1.67, -78.65),
                  readPosition: () async {
                    calls++;
                    if (mode == 2) throw StateError('GPS no disponible');
                    return mode == 0
                        ? const LatLng(-1.67, -78.65)
                        : const LatLng(-1.70, -78.65);
                  },
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(result, JourneyStartChoice.start);
      mode = 1;
      result = null;
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(find.textContaining('km'), findsOneWidget);
      await tester.tap(find.text('Acercarme al punto inicial'));
      await tester.pumpAndSettle();
      expect(result, JourneyStartChoice.approach);
      mode = 2;
      result = null;
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      final before = calls;
      await tester.tap(find.text('Reintentar GPS'));
      await tester.pumpAndSettle();
      expect(calls, before + 1);
      await tester.tap(find.text('Continuar manualmente'));
      await tester.pumpAndSettle();
      expect(result, JourneyStartChoice.start);
    },
  );
}
