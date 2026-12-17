import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_stops_layer.dart';

void main() {
  testWidgets('agrupación permite elegir paradas que comparten coordenadas', (
    tester,
  ) async {
    const point = LatLng(-1.67, -78.65);
    LatLng? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlutterMap(
            options: const MapOptions(initialCenter: point, initialZoom: 14),
            children: [
              JourneyStopsLayer(
                points: const [point, point],
                names: const ['Origen', 'Mercado'],
                onSelect: (value) => selected = value,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.byTooltip('A · Origen\nB · Mercado'));
    await tester.pumpAndSettle();
    expect(find.text('Paradas en esta zona'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'B · Mercado'));
    await tester.pumpAndSettle();
    expect(selected, point);
    expect(find.text('Paradas en esta zona'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
