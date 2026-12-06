import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/features/map/data/models/route_preview.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/map_route_panel.dart';

void main() {
  const route = RoutePreview(
    points: [LatLng(-1.24, -78.63), LatLng(-1.26, -78.50)],
    distanceMeters: 35300,
    durationSeconds: 2460,
  );

  testWidgets('prioriza distancia y tiempo y permite cerrar la ruta', (
    tester,
  ) async {
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 330,
              child: MapRoutePanel(
                route: route,
                destination: 'Quinta Don Julio',
                onClose: () => closed = true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ruta a Quinta Don Julio'), findsOneWidget);
    expect(find.text('41 min'), findsOneWidget);
    expect(find.text('35,3 km'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar ruta'));
    expect(closed, isTrue);
  });

  testWidgets('admite texto ampliado y respeta movimiento reducido', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MediaQuery(
              data: const MediaQueryData(
                disableAnimations: true,
                textScaler: TextScaler.linear(2),
              ),
              child: SizedBox(
                width: 288,
                child: MapRoutePanel(
                  route: route,
                  destination: 'Asociación de productores de la zona norte',
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final motion = tester.widget<TweenAnimationBuilder<double>>(
      find.byType(TweenAnimationBuilder<double>),
    );
    expect(motion.duration, Duration.zero);
    expect(find.byTooltip('Cerrar ruta').hitTestable(), findsOneWidget);
  });
}
