import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_stops_layer.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_calculation_summary.dart';

void main() {
  test('fechas naturales usan el día de Ecuador', () {
    final now = DateTime.utc(2026, 12, 17, 2);
    expect(
      journeyNaturalTime(DateTime.utc(2026, 12, 17, 3), now: now),
      'Hoy · 22:00',
    );
    expect(
      journeyNaturalTime(DateTime.utc(2026, 12, 17, 13), now: now),
      'Mañana · 08:00',
    );
  });
  testWidgets(
    'agrupa paradas por zoom sin alterar coordenadas; permite consultar nombres',
    (tester) async {
      const points = [LatLng(0, 0), LatLng(0, .001)];
      final controller = MapController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FlutterMap(
              mapController: controller,
              options: const MapOptions(
                initialCenter: LatLng(0, 0),
                initialZoom: 10,
              ),
              children: const [
                JourneyStopsLayer(
                  points: points,
                  names: ['Mercado A', 'Mercado B'],
                  next: 0,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers.length,
        1,
      );
      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();
      expect(find.text('A · Mercado A'), findsOneWidget);
      expect(find.text('B · Mercado B'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      controller.move(const LatLng(0, 0), 18);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MarkerLayer>(find.byType(MarkerLayer))
            .markers
            .map((m) => m.point),
        points,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
