import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_location_source.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_location_notice.dart';

void main() {
  testWidgets(
    'permiso bloqueado abre ajustes Android y GPS apagado abre ubicación sin acumular avisos',
    (tester) async {
      final calls = <String>[];
      const channel = MethodChannel('flutter.baseflow.com/geolocator');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call.method);
        return true;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      late BuildContext page;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) {
                page = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      showJourneyLocationNotice(page, JourneyGpsAccess.deniedForever);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abrir ajustes'));
      await tester.pumpAndSettle();
      expect(calls, contains('openAppSettings'));
      showJourneyLocationNotice(page, JourneyGpsAccess.deniedForever);
      showJourneyLocationNotice(page, JourneyGpsAccess.serviceOff);
      await tester.pumpAndSettle();
      expect(find.text('Abrir ajustes'), findsNothing);
      await tester.tap(find.text('Activar GPS'));
      await tester.pumpAndSettle();
      expect(calls, contains('openLocationSettings'));
    },
  );
}
