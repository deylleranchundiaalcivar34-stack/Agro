import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/features/map/data/models/route_preview.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/journey_calculation.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/producer_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/visit_request.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/producer_journeys_repository.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_route_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/journey_planner_view.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/visit_requests_view.dart';

import 'visit_requests_test.dart' show Repo, row;

class _Journeys extends ProducerJourneysRepository {
  _Journeys(String status)
    : rows = [
        ProducerJourney(
          id: 'original',
          title: 'Prueba',
          status: status == 'calculado' ? 'borrador' : status,
          calculation: status == 'calculado'
              ? JourneyCalculation(
                  route: const RoutePreview(
                    points: [LatLng(-1.6, -78.6), LatLng(-1.7, -78.7)],
                    distanceMeters: 1000,
                    durationSeconds: 120,
                  ),
                  legs: const [JourneyLeg(1000, 120)],
                  waypoints: const [LatLng(-1.6, -78.6), LatLng(-1.7, -78.7)],
                )
              : null,
          departure: DateTime(2030),
          stops: const [
            JourneyStop(name: 'Origen', point: LatLng(-1.6, -78.6)),
            JourneyStop(name: 'Parada', point: LatLng(-1.7, -78.7)),
          ],
        ),
      ];
  List<ProducerJourney> rows;
  JourneyDraft? saved;
  bool failSave = false;
  @override
  Future<bool> supportsDrafts() async => true;
  @override
  Future<List<ProducerJourney>> listMine() async => rows;
  @override
  Future<void> saveDraft(JourneyDraft draft) async {
    if (failSave) throw StateError('No se confirmó la copia. Reintenta.');
    saved = draft;
    rows.add(
      ProducerJourney(
        id: draft.id!,
        title: draft.title,
        status: 'borrador',
        departure: draft.departure,
        stops: draft.stops,
      ),
    );
  }
}

class _Requests extends Repo {
  _Requests(this.journeys) {
    records = [VisitRequest.fromMap(row(state: 'aceptada'))];
  }
  final _Journeys journeys;
  String? target;
  @override
  Future<void> incorporate(VisitRequest request, String journey) async {
    target = journey;
    final index = journeys.rows.indexWhere((j) => j.id == journey);
    final original = journeys.rows[index];
    journeys.rows[index] = ProducerJourney(
      id: original.id,
      title: original.title,
      status: original.status,
      departure: original.departure,
      stops: [
        ...original.stops,
        JourneyStop(
          name: request.name,
          point: request.point,
          visitMinutes: request.minutes,
          visitRequestId: request.id,
        ),
      ],
    );
    records = [
      VisitRequest.fromMap({...row(state: 'aceptada'), 'incorporada': true}),
    ];
  }
}

class _Routes extends JourneyRouteRepository {
  List<LatLng>? calculated;
  @override
  Future<JourneyCalculation> calculate(List<LatLng> points) async {
    calculated = points;
    return JourneyCalculation(
      route: RoutePreview(
        points: points,
        distanceMeters: 1000,
        durationSeconds: 120,
      ),
      legs: List.generate(
        points.length - 1,
        (_) =>
            JourneyLeg(1000 / (points.length - 1), 120 / (points.length - 1)),
      ),
      waypoints: points,
    );
  }
}

void main() {
  for (final failure in ['guardado', 'sesión']) {
    testWidgets('fallo de $failure no incorpora ni modifica el original', (
      tester,
    ) async {
      final journeys = _Journeys('guardado')..failSave = failure == 'guardado';
      final repo = _Requests(journeys);
      addTearDown(repo.events.close);
      await tester.pumpWidget(
        MaterialApp(
          home: VisitRequestsView(
            repository: repo,
            journeysRepository: journeys,
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Incorporar al recorrido'));
      await tester.pumpAndSettle();
      if (failure == 'sesión') repo.actor = 'buyer';
      await tester.tap(find.text('Prueba'));
      await tester.pumpAndSettle();
      expect(repo.target, isNull);
      expect(journeys.saved, isNull);
      expect(journeys.rows.length, 1);
      expect(find.byType(JourneyPlannerView), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  for (final status in ['borrador', 'guardado', 'calculado']) {
    testWidgets(
      'incorporación desde $status abre mapa sin modificar la ruta guardada',
      (tester) async {
        final journeys = _Journeys(status);
        final repo = _Requests(journeys);
        final routes = _Routes();
        addTearDown(repo.events.close);
        await tester.pumpWidget(
          MaterialApp(
            home: VisitRequestsView(
              repository: repo,
              journeysRepository: journeys,
              routeRepository: routes,
              showTiles: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Incorporar al recorrido'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            status == 'borrador'
                ? 'Añadir al borrador'
                : 'Crear copia y añadir visita',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Prueba'));
        await tester.pumpAndSettle();
        expect(find.byType(JourneyPlannerView), findsOneWidget);
        expect(routes.calculated!.last, repo.records.single.point);
        final planner = tester.widget<JourneyPlannerView>(
          find.byType(JourneyPlannerView),
        );
        expect(
          planner.draft!.stops.last.visitRequestId,
          repo.records.single.id,
        );
        expect(planner.draft!.stops.last.visitMinutes, 15);
        if (status != 'borrador') {
          expect(repo.target, isNot('original'));
          expect(journeys.saved!.departure, isNull);
          expect(journeys.saved!.calculation, isNull);
          expect(journeys.rows.first.stops.length, 2);
          expect(
            journeys.rows.first.status,
            status == 'calculado' ? 'borrador' : status,
          );
        } else {
          expect(repo.target, 'original');
          expect(journeys.saved, isNull);
        }
        expect(repo.records.single.incorporated, isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'comprador conoce el siguiente paso sin poder editar el recorrido',
    (tester) async {
      final repo = Repo()
        ..actor = 'buyer'
        ..records = [VisitRequest.fromMap(row(state: 'aceptada'))];
      addTearDown(repo.events.close);
      await tester.pumpWidget(
        MaterialApp(
          home: VisitRequestsView(repository: repo, showTiles: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('El productor aún debe incorporarla'),
        findsOneWidget,
      );
      expect(find.text('Incorporar al recorrido'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
