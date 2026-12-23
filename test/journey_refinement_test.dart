import 'map_panel_test_helpers.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/visit_requests_view.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/journey_calculation.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/producer_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/journey_schedule.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/producer_journeys_repository.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_schedule_repository.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_route_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/producer_routes_view.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/journey_planner_view.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/agro_map_panel.dart';

import 'journey_execution_test.dart' show fixture, startTime;
import 'visit_requests_test.dart' show Repo;

ProducerJourney plan(String name, {bool calculated = true}) {
  final original = JourneyExecution.fromMap(fixture()).plan;
  return ProducerJourney(
    id: name,
    title: name,
    status: 'borrador',
    departure: null,
    stops: original.stops,
    calculation: calculated ? original.calculation : null,
    distanceMeters: calculated ? original.distanceMeters : null,
    durationSeconds: calculated ? original.durationSeconds : null,
  );
}

class _Plans extends ProducerJourneysRepository {
  JourneyDraft? saved;
  int capabilityReads = 0;
  @override
  Future<bool> supportsDrafts() async {
    capabilityReads++;
    return true;
  }

  @override
  Future<void> saveDraft(JourneyDraft draft) async {
    saved = draft;
  }

  @override
  Future<List<ProducerJourney>> listMine() async => [
    plan('Plan guardado'),
    plan('Borrador pendiente', calculated: false),
  ];
}

class _Schedules extends JourneyScheduleRepository {
  _Schedules({this.active = false});
  final bool active;
  String state = 'activa';
  @override
  Future<void> changeState(JourneySchedule schedule, String value) async {
    state = value;
  }

  @override
  Future<ExecutionReading> execution({String? id}) async => ExecutionReading(
    active ? JourneyExecution.fromMap(fixture()) : null,
    startTime,
  );
  @override
  Future<JourneySchedulesData> load() async => JourneySchedulesData(
    [
      JourneySchedule(
        id: 'schedule',
        journeyId: 'Plan guardado',
        kind: 'semanal',
        start: DateTime(2027),
        hour: 8,
        minute: 0,
        days: [1, 3],
        state: state,
        next: DateTime.now().add(const Duration(days: 2)),
        plan: plan('Próxima visita'),
      ),
    ],
    [
      JourneyExecution.fromMap({
        ...fixture(state: 'finalizada'),
        'id_ejecucion': 'history',
      }),
    ],
  );
}

class _Routes extends JourneyRouteRepository {
  int calls = 0;
  @override
  Future<JourneyCalculation> calculate(List<LatLng> points) async {
    calls++;
    return JourneyExecution.fromMap(fixture()).plan.calculation!;
  }
}

Future<void> reveal(
  WidgetTester tester,
  Finder finder,
  double delta, {
  Finder? scrollable,
}) => tester.scrollUntilVisible(
  finder,
  delta,
  scrollable: scrollable ?? find.byType(Scrollable).first,
);

Future<void> section(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.byTooltip('Ver secciones'));
  await tester.tap(find.byTooltip('Ver secciones'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'productor → recorridos → solicitudes → regresar conserva estado',
    (tester) async {
      final repo = Repo();
      addTearDown(repo.events.close);
      final router = GoRouter(
        initialLocation: AppRoutes.producerRoutes,
        routes: [
          GoRoute(
            path: AppRoutes.producerRoutes,
            builder: (_, _) => ProducerRoutesView(
              repository: _Plans(),
              scheduleRepository: _Schedules(),
              showTiles: false,
            ),
          ),
          GoRoute(
            path: AppRoutes.visitRequests,
            builder: (_, _) =>
                VisitRequestsView(repository: repo, showTiles: false),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      final previous = tester.state(find.byType(ProducerRoutesView));
      await tester.ensureVisible(find.text('Solicitudes de visita'));
      final offset = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;
      await tester.tap(find.text('Solicitudes de visita'));
      await tester.pumpAndSettle();
      expect(find.byType(VisitRequestsView), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Aceptar'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(ProducerRoutesView)), same(previous));
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .pixels,
        closeTo(offset, 1),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'consulta del recorrido usa paradas y cálculo guardados sin consultas ni edición',
    (tester) async {
      final original = plan('Visita comercial');
      final repository = _Plans(), routes = _Routes();
      var starts = 0, schedules = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyPlannerView(
            readOnly: true,
            showTiles: false,
            journeysRepository: repository,
            routeRepository: routes,
            draft: JourneyDraft(
              id: original.id,
              title: original.title,
              stops: original.stops,
              calculation: original.calculation,
            ),
            onStart: () => starts++,
            onSchedule: () => schedules++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(repository.capabilityReads, 0);
      expect(routes.calls, 0);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byType(PolylineLayer), findsOneWidget);
      expect(find.byTooltip('Opciones de parada A'), findsNothing);
      expect(find.byTooltip('Arrastrar parada A'), findsNothing);
      expect(find.text('Añadir parada'), findsNothing);
      await revealPanel(tester, find.text('Programar salida'));
      await tester.tap(find.text('Programar salida'));
      await tester.pumpAndSettle();
      expect(schedules, 1);
      await tester.tap(find.text('Iniciar recorrido'));
      await tester.pumpAndSettle();
      expect(starts, 1);
      expect(repository.saved, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'menú de programación conserva suspensión y cancelación con confirmación',
    (tester) async {
      final schedules = _Schedules();
      await tester.pumpWidget(
        MaterialApp(
          home: ProducerRoutesView(
            repository: _Plans(),
            scheduleRepository: schedules,
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await reveal(
        tester,
        find.byTooltip('Opciones de programación Próxima visita'),
        120,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byTooltip('Opciones de programación Próxima visita'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suspender'));
      await tester.pumpAndSettle();
      expect(schedules.state, 'suspendida');
      await section(tester, 'Programados');
      await reveal(
        tester,
        find.byTooltip('Opciones de programación Próxima visita'),
        120,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byTooltip('Opciones de programación Próxima visita'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reactivar / editar'), findsOneWidget);
      await tester.tap(find.text('Cancelar programación'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cancelar programación?'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Cancelar programación'),
      );
      await tester.pumpAndSettle();
      expect(schedules.state, 'cancelada');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Mis recorridos destaca el activo y separa planes, borradores, programaciones e historial',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ProducerRoutesView(
            repository: _Plans(),
            scheduleRepository: _Schedules(active: true),
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Recorrido activo'), findsOneWidget);
      expect(find.text('Continuar recorrido'), findsOneWidget);
      await reveal(tester, find.text('Próxima salida'), 160);
      await tester.pumpAndSettle();
      expect(find.text('Próxima visita'), findsOneWidget);
      await reveal(tester, find.text('Plan guardado'), 160);
      await tester.pumpAndSettle();
      expect(find.text('Borrador pendiente'), findsNothing);
      await section(tester, 'Borradores');
      await reveal(tester, find.text('Borrador pendiente'), 120);
      expect(find.text('Plan guardado'), findsNothing);
      await section(tester, 'Programados');
      expect(
        find.byTooltip('Opciones del recorrido Plan guardado'),
        findsNothing,
      );
      await section(tester, 'Historial');
      await reveal(tester, find.text('Ver resumen'), 120);
      expect(find.textContaining('Finalizado'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'menú del plan conserva programación, clima y duplicación independiente',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ProducerRoutesView(
            repository: _Plans(),
            scheduleRepository: _Schedules(),
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await reveal(
        tester,
        find.byTooltip('Opciones del recorrido Plan guardado'),
        150,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Opciones del recorrido Plan guardado'));
      await tester.pumpAndSettle();
      expect(find.text('Clima por parada'), findsOneWidget);
      expect(find.text('Programar salida'), findsOneWidget);
      await tester.tap(find.text('Duplicar recorrido'));
      await tester.pumpAndSettle();
      final editor = tester.widget<JourneyPlannerView>(
        find.byType(JourneyPlannerView),
      );
      expect(editor.draft!.id, isNull);
      expect(editor.draft!.title, 'Copia de Plan guardado');
      expect(editor.draft!.stops.length, 3);
      expect(editor.draft!.calculation, isNotNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'planificador prioriza calcular y guardar sin consultas automáticas y pide nombre al guardar',
    (tester) async {
      final original = plan('');
      final repository = _Plans(), routes = _Routes();
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyPlannerView(
            showTiles: false,
            journeysRepository: repository,
            routeRepository: routes,
            draft: JourneyDraft(title: '', stops: original.stops),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(routes.calls, 0);
      await revealPanel(tester, find.text('Calcular recorrido'));
      await tester.tap(find.text('Calcular recorrido'));
      await tester.pumpAndSettle();
      expect(routes.calls, 1);
      expect(find.byType(PolylineLayer), findsOneWidget);
      await revealPanel(tester, find.text('Guardar calculado'));
      await tester.tap(find.text('Guardar calculado'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField),
        'Visitas de la semana',
      );
      await tester.tap(find.text('Aplicar'));
      await tester.pumpAndSettle();
      expect(repository.saved!.title, 'Visitas de la semana');
      expect(repository.saved!.calculation, isNotNull);
      expect(repository.saved!.stops.length, 3);
      expect(routes.calls, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'mapa conserva panel al 50%, doce paradas y controles accesibles con texto ampliado',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: JourneyPlannerView(
            showTiles: false,
            journeysRepository: _Plans(),
            draft: JourneyDraft(
              title: 'Plan de doce visitas',
              stops: [
                for (var i = 0; i < 12; i++)
                  JourneyStop(
                    name: 'Parada $i',
                    point: LatLng(-1.67 - i * .001, -78.65),
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final panel = tester.widget<AgroMapPanel>(find.byType(AgroMapPanel));
      panel.controller.jumpTo(.5);
      await tester.pumpAndSettle();
      expect(panel.controller.size, .5);
      await reveal(
        tester,
        find.text('Calcular recorrido'),
        140,
        scrollable: find
            .descendant(
              of: find.byType(AgroMapPanel),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Calcular recorrido').hitTestable(), findsOneWidget);
      expect(
        find.byTooltip('Volver a mi ubicación').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
