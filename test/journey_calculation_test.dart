import 'dart:async';

import 'map_panel_test_helpers.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/journey_calculation.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/producer_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_route_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/journey_planner_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/producer_journeys_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/journey_planner_view.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/agro_map_panel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_stop_tile.dart';

final stops = [
  const JourneyStop(name: 'A', point: LatLng(-1.67, -78.65), visitMinutes: 20),
  const JourneyStop(name: 'B', point: LatLng(-1.68, -78.65), visitMinutes: 10),
  const JourneyStop(name: 'C', point: LatLng(-1.69, -78.65), visitMinutes: 5),
];
final payload = <String, dynamic>{
  'points': [
    for (final s in stops)
      {'latitude': s.point.latitude, 'longitude': s.point.longitude},
  ],
  'distanceMeters': 10000,
  'durationSeconds': 3000,
  'segments': [
    {'distanceMeters': 4000, 'durationSeconds': 1200},
    {'distanceMeters': 6000, 'durationSeconds': 1800},
  ],
};
JourneyCalculation calculation() =>
    JourneyCalculation.fromMap(payload, stops.map((s) => s.point).toList());

class _Routes extends JourneyRouteRepository {
  int calls = 0;
  final pending = Completer<JourneyCalculation>();
  @override
  Future<JourneyCalculation> calculate(List<LatLng> points) {
    calls++;
    expect(points, stops.map((s) => s.point).toList());
    return pending.future;
  }
}

class _SavedPlans extends ProducerJourneysRepository {
  JourneyDraft? saved;
  @override
  Future<bool> supportsDrafts() async => true;
  @override
  Future<void> saveDraft(JourneyDraft draft) async {
    saved = draft;
  }
}

void main() {
  test(
    'dos visitas en el mismo lugar conservan duración y tramo cero al guardar',
    () {
      final visits = [
        stops[0],
        stops[1],
        JourneyStop(
          name: 'Visita aceptada',
          point: stops[1].point,
          visitMinutes: 15,
          visitRequestId: 'solicitud',
        ),
      ];
      final route = JourneyCalculation.fromMap({
        ...payload,
        'points': [
          for (final visit in visits.take(2))
            {
              'latitude': visit.point.latitude,
              'longitude': visit.point.longitude,
            },
        ],
        'segments': [
          {'distanceMeters': 10000, 'durationSeconds': 3000},
          {'distanceMeters': 0, 'durationSeconds': 0},
        ],
      }, visits.map((s) => s.point).toList());
      final vm = JourneyPlannerViewModel(
        draft: JourneyDraft(
          title: 'Visitas',
          stops: visits,
          calculation: route,
          departure: DateTime.utc(2030, 1, 1, 12),
        ),
      );
      expect(vm.stops.length, 3);
      expect(vm.stops.last.visitRequestId, 'solicitud');
      expect(vm.totalSeconds, 3000 + (10 + 15) * 60);
      expect(
        vm.arrivalAt(2),
        vm.arrivalAt(1)!.add(const Duration(minutes: 10)),
      );
      final restored = JourneyCalculation.fromGeometry(
        route.toGeometry(),
        visits.map((s) => s.point).toList(),
      );
      expect(restored!.legs.last.durationSeconds, 0);
      vm.dispose();
    },
  );
  test('editar nombre y visita conserva carretera y actualiza horarios', () {
    final route = calculation();
    final departure = DateTime.utc(2027, 1, 1, 12);
    final vm = JourneyPlannerViewModel(
      draft: JourneyDraft(
        title: 'Plan',
        stops: stops,
        calculation: route,
        departure: departure,
      ),
    );
    final arrival = vm.arrivalAt(2)!;
    vm.edit(1, stops[1].copyWith(name: 'Mercado', visitMinutes: 25));
    expect(vm.calculation, same(route));
    expect(vm.arrivalAt(2), arrival.add(const Duration(minutes: 15)));
    vm.move(1, 0);
    expect(vm.calculation, same(route));
    vm.move(1, -1);
    expect(vm.calculation, isNull);
    vm.dispose();
  });
  testWidgets('ordenamiento del panel actualiza letras e invalida la ruta', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(420, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _SavedPlans();
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyPlannerView(
          showTiles: false,
          journeysRepository: repository,
          draft: JourneyDraft(
            title: 'Orden',
            stops: stops,
            calculation: calculation(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester
        .widget<AgroMapPanel>(find.byType(AgroMapPanel))
        .controller
        .jumpTo(.65);
    await tester.pumpAndSettle();
    await revealPanel(tester, find.byTooltip('Arrastrar parada A'));
    tester
        .widget<SliverReorderableList>(find.byType(SliverReorderableList))
        .onReorderItem!(0, 2);
    await tester.pumpAndSettle();
    final rows = tester
        .widgetList<JourneyStopTile>(find.byType(JourneyStopTile))
        .toList();
    rows.sort((a, b) => a.index.compareTo(b.index));
    expect(rows.first.stop.name, 'B');
    expect(rows.first.label, 'A');
    expect(rows[1].stop.name, 'C');
    expect(rows[2].stop.name, 'A');
    expect(rows[2].label, 'C');
    expect(rows[1].label, 'B');
    expect(find.byType(PolylineLayer), findsNothing);
    expect(find.text('Calcular recorrido'), findsOneWidget);
    await tester.tap(find.byTooltip('Opciones del recorrido'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar borrador'));
    await tester.pumpAndSettle();
    expect(repository.saved!.stops.map((s) => s.name), ['B', 'C', 'A']);
  });
  testWidgets(
    'reabre una ruta calculada con polilínea completa y permite guardarla',
    (tester) async {
      final repository = _SavedPlans();
      final c = calculation();
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyPlannerView(
            showTiles: false,
            journeysRepository: repository,
            draft: JourneyDraft(
              title: 'Ruta calculada',
              stops: stops,
              departure: DateTime(2026, 12, 14, 8),
              calculation: c,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final layer = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
      expect(layer.polylines.single.points, c.route.points);
      await revealPanel(tester, find.text('Guardar calculado'));
      expect(find.text('Guardar calculado'), findsOneWidget);
      await tester.tap(find.text('Guardar calculado'));
      await tester.pumpAndSettle();
      expect(repository.saved!.calculation!.legs.length, 2);
      expect(repository.saved!.departure, DateTime(2026, 12, 14, 8));
      expect(tester.takeException(), isNull);
    },
  );
  test('distancia, visitas y llegadas cruzan medianoche sin sumar estancia previa a salida', () {
    final departure = DateTime(2026, 12, 12, 23, 40);
    final model = JourneyPlannerViewModel(
      draft: JourneyDraft(
        title: 'Ruta',
        stops: stops,
        departure: departure,
        calculation: calculation(),
      ),
    );
    addTearDown(model.dispose);
    expect(model.visitSeconds, 900);
    expect(model.totalSeconds, 3900);
    expect(model.arrivalAt(1), DateTime(2026, 12, 13, 0, 0));
    expect(model.arrivalAt(2), DateTime(2026, 12, 13, 0, 40));
    model.setDeparture(DateTime(2026, 12, 14, 8));
    expect(model.arrivalAt(2), DateTime(2026, 12, 14, 9));
    expect(model.calculation, isNotNull);
  });
  test('guardado y reapertura conservan geometría y tramos; rechaza un orden diferente', () {
    final c = calculation();
    expect(
      JourneyCalculation.fromGeometry(
        c.toGeometry(),
        stops.map((s) => s.point).toList(),
      )!.legs.length,
      2,
    );
    expect(
      JourneyCalculation.fromGeometry(
        c.toGeometry(),
        stops.reversed.map((s) => s.point).toList(),
      ),
      isNull,
    );
    expect(
      () => JourneyCalculation.fromMap({
        ...payload,
        'segments': [],
      }, stops.map((s) => s.point).toList()),
      throwsFormatException,
    );
    expect(
      () => JourneyCalculation.fromMap({
        ...payload,
        'distanceMeters': 500,
      }, stops.map((s) => s.point).toList()),
      throwsFormatException,
    );
  });
  test('todas las modificaciones de paradas invalidan la ruta anterior', () {
    for (final edit in <void Function(JourneyPlannerViewModel)>[
      (m) => m.add(stops.first),
      (m) => m.remove(1),
      (m) => m.edit(1, stops[1].copyWith(point: const LatLng(-1.7, -78.7))),
      (m) => m.reorder(0, 3),
      (m) => m.move(0, 1),
    ]) {
      final m = JourneyPlannerViewModel(
        draft: JourneyDraft(
          title: 'Ruta',
          stops: stops,
          calculation: calculation(),
        ),
      );
      edit(m);
      expect(m.calculation, isNull);
      m.dispose();
    }
  });
  test('un clic repetido comparte la solicitud; descarta resultados si cambian las paradas', () async {
    final r = _Routes(),
        m = JourneyPlannerViewModel(
          draft: JourneyDraft(title: 'Ruta', stops: stops),
        );
    final pending = m.calculate(r);
    await m.calculate(r);
    expect(r.calls, 1);
    m.move(0, 1);
    r.pending.complete(calculation());
    await pending;
    expect(m.calculation, isNull);
    expect(m.calculating, isFalse);
    m.dispose();
  });
  test(
    'un cálculo válido no vuelve a consultar al cambiar hora o pulsar de nuevo',
    () async {
      final r = _Routes(),
          m = JourneyPlannerViewModel(
            draft: JourneyDraft(title: 'Ruta', stops: stops),
          );
      final p = m.calculate(r);
      r.pending.complete(calculation());
      await p;
      m.setDeparture(DateTime(2026, 12, 14, 8));
      await m.calculate(r);
      expect(r.calls, 1);
      expect(m.snapshot().calculation, isNotNull);
      m.dispose();
    },
  );
}
