import 'map_panel_test_helpers.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/journey_schedule.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_schedule_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/journey_execution_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/journey_execution_view.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/producer_routes_view.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/producer_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/producer_journeys_repository.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/agro_map_panel.dart';

final startTime = DateTime.utc(2027, 1, 5, 13);
Map<String, dynamic> fixture({
  String state = 'en_curso',
  int revision = 1,
  List<Map<String, dynamic>>? actual,
}) => {
  'id_ejecucion': 'execution',
  'estado': state,
  'revision': revision,
  'salida_at': startTime.toIso8601String(),
  'fin_estimado_at': startTime
      .add(const Duration(minutes: 45))
      .toIso8601String(),
  'inicio_real_at': startTime.toIso8601String(),
  'comandos': <String, dynamic>{},
  'paradas_reales':
      actual ??
      [
        for (var i = 0; i < 3; i++) {'orden': i, 'estado': 'pendiente'},
      ],
  'plan': {
    'id_recorrido': 'plan',
    'titulo': 'Ruta de prueba',
    'estado': 'borrador',
    'distancia_metros': 2000,
    'duracion_segundos': 2700,
    'recorrido_paradas': [
      for (var i = 0; i < 3; i++)
        {
          'orden': i,
          'nombre': 'Punto ${i + 1}',
          'latitud': -1.67 - i * .01,
          'longitud': -78.65,
          'duracion_visita_minutos': i == 0
              ? 0
              : i == 1
              ? 10
              : 15,
        },
    ],
    'geometria': {
      'type': 'LineString',
      'coordinates': [
        [-78.65, -1.67],
        [-78.65, -1.68],
        [-78.65, -1.69],
      ],
      'waypoints': [
        [-78.65, -1.67],
        [-78.65, -1.68],
        [-78.65, -1.69],
      ],
      'distanceMeters': 2000,
      'durationSeconds': 1200,
      'segments': [
        {'distanceMeters': 1000, 'durationSeconds': 600},
        {'distanceMeters': 1000, 'durationSeconds': 600},
      ],
    },
  },
};

class _Repo extends JourneyScheduleRepository {
  Map<String, dynamic>? row = fixture();
  bool fail = false;
  int loads = 0;
  final calls = <Map<String, dynamic>>[];
  Completer<ExecutionReading>? pending;
  @override
  Future<JourneySchedulesData> load() async => JourneySchedulesData(
    [],
    row == null ? [] : [JourneyExecution.fromMap(row!)],
  );
  ExecutionReading get reading => ExecutionReading(
    row == null ? null : JourneyExecution.fromMap(row!),
    startTime,
  );
  @override
  Future<ExecutionReading> execution({String? id}) async {
    loads++;
    return pending?.future ?? reading;
  }

  @override
  Future<ExecutionReading> startExecution(Map<String, dynamic> params) async {
    calls.add(Map.from(params));
    if (fail) throw TimeoutException('simulada');
    return reading;
  }

  @override
  Future<ExecutionReading> operateExecution(Map<String, dynamic> params) async {
    calls.add(Map.from(params));
    if (fail) throw TimeoutException('simulada');
    if (params['p_accion'] == 'llegar') {
      final stops = row!['paradas_reales'] as List;
      stops[params['p_orden']] = {
        'orden': params['p_orden'],
        'estado': 'en_visita',
        'llegada_real_at': startTime.toIso8601String(),
      };
    }
    row!['revision'] = (row!['revision'] as int) + 1;
    (row!['comandos'] as Map)[params['p_clave']] = {};
    return reading;
  }
}

class _Journeys extends ProducerJourneysRepository {
  @override
  Future<List<ProducerJourney>> listMine() async => [
    JourneyExecution.fromMap(fixture()).plan,
  ];
}

void main() {
  test(
    'tiempo real conserva días abiertos y retraso usa el fin planificado',
    () {
      final e = JourneyExecution.fromMap(fixture());
      final later = e.end.add(const Duration(days: 2, minutes: 1));
      expect(executionDuration(172865), '2 d 0 h 1 min 5 s');
      expect(executionDelayLabel(e, later), contains('2 d 0 h 1 min'));
      expect(executionDelayLabel(e, later), contains('sigue abierto'));
      expect(e.elapsed(later), later.difference(e.startedAt!));
      final closed = JourneyExecution.fromMap({
        ...fixture(state: 'finalizada'),
        'fin_real_at': e.end.toIso8601String(),
      });
      expect(
        closed.elapsed(later),
        closed.elapsed(later.add(const Duration(days: 5))),
      );
      expect(executionDelayLabel(closed, later), contains('sin retraso'));
    },
  );
  testWidgets('el panel activo permite arrastre continuo hasta el máximo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final model = JourneyExecutionViewModel(_Repo());
    await model.load();
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.6)),
          child: child!,
        ),
        home: JourneyExecutionView(model: model, showTiles: false),
      ),
    );
    await tester.pumpAndSettle();
    final panel = tester.widget<AgroMapPanel>(find.byType(AgroMapPanel));
    expect(find.textContaining('Próxima parada').hitTestable(), findsOneWidget);
    expect(
      find.textContaining('Llegada estimada:').hitTestable(),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(FilledButton, 'Llegué').hitTestable(),
      findsOneWidget,
    );
    expect(
      tester
          .widget<DraggableScrollableSheet>(
            find.byType(DraggableScrollableSheet),
          )
          .maxChildSize,
      .65,
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('agro-map-panel-handle'))),
    );
    for (var i = 0; i < 25; i++) {
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(panel.controller.size, closeTo(.65, .001));
    final action = find.widgetWithText(FilledButton, 'Llegué');
    final actionBounds = tester.getRect(action);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(action.hitTestable(), findsOneWidget);
    expect(tester.getRect(action), actionBounds);
    expect(
      tester.getRect(find.byType(CustomScrollView)).bottom,
      lessThanOrEqualTo(
        tester.getRect(find.textContaining('Próxima parada')).top,
      ),
    );
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });
  testWidgets(
    'todas las paradas resueltas dejan únicamente Finalizar como acción principal',
    (tester) async {
      final repo = _Repo()
        ..row = fixture(
          actual: [
            for (var i = 0; i < 3; i++) {'orden': i, 'estado': 'completada'},
          ],
        );
      final model = JourneyExecutionViewModel(repo);
      await model.load();
      await tester.pumpWidget(
        MaterialApp(home: JourneyExecutionView(model: model, showTiles: false)),
      );
      await tester.pumpAndSettle();
      await revealPanel(tester, find.text('Finalizar'));
      expect(find.widgetWithText(FilledButton, 'Finalizar'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Llegué'), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'Registrar salida'),
        findsNothing,
      );
      await tester.tap(find.text('Finalizar'));
      await tester.pumpAndSettle();
      expect(find.text('¿Finalizar recorrido?'), findsOneWidget);
      await tester.tap(find.text('Volver'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      model.dispose();
    },
  );
  testWidgets(
    'Mis recorridos recupera el activo y abre su ejecución sin crear otra',
    (tester) async {
      final repo = _Repo();
      await tester.pumpWidget(
        MaterialApp(
          home: ProducerRoutesView(
            repository: _Journeys(),
            scheduleRepository: repo,
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Continuar recorrido'), findsOneWidget);
      await tester.tap(find.text('Continuar recorrido'));
      await tester.pumpAndSettle();
      await revealPanel(tester, find.text('Llegué'));
      expect(find.text('Llegué'), findsOneWidget);
      expect(repo.calls, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test(
    'ETA conserva tramos y visitas, se ajusta a adelantos y retrasos sin ORS',
    () {
      final e = JourneyExecution.fromMap(
        fixture(
          actual: [
            {
              'estado': 'completada',
              'llegada_real_at': startTime.toIso8601String(),
              'salida_real_at': startTime
                  .add(const Duration(minutes: 5))
                  .toIso8601String(),
              'permanencia_segundos': 300,
            },
            {'estado': 'pendiente'},
            {'estado': 'pendiente'},
          ],
        ),
      );
      expect(
        e.plannedArrivals.last,
        startTime.add(const Duration(minutes: 30)),
      );
      expect(
        e.estimatedArrivals(startTime.add(const Duration(minutes: 6)))[1],
        startTime.add(const Duration(minutes: 15)),
      );
      expect(
        e.estimatedArrivals(startTime.add(const Duration(minutes: 25)))[1],
        startTime.add(const Duration(minutes: 25)),
      );
      expect(
        e.estimatedEnd(startTime.add(const Duration(minutes: 25))),
        startTime.add(const Duration(minutes: 60)),
      );
      expect(e.plan.durationSeconds, 2700);
      expect(e.nextStop, 1);
      expect(e.actualStops.first.visitSeconds, 300);
    },
  );
  test(
    'omitir visitas mantiene la carretera y no añade permanencia ficticia',
    () {
      final e = JourneyExecution.fromMap(
        fixture(
          actual: [
            {
              'estado': 'completada',
              'salida_real_at': startTime.toIso8601String(),
            },
            {'estado': 'omitida', 'motivo': 'Cerrado'},
            {'estado': 'pendiente'},
          ],
        ),
      );
      expect(e.nextStop, 2);
      expect(
        e.estimatedArrivals(startTime).last,
        startTime.add(const Duration(minutes: 20)),
      );
      expect(
        e.estimatedEnd(startTime),
        startTime.add(const Duration(minutes: 35)),
      );
      expect(e.plan.calculation!.route.distanceMeters, 2000);
    },
  );
  test('la visita final retrasada no muestra un fin estimado en el pasado', () {
    final row = fixture(
      actual: [
        {'estado': 'completada', 'salida_real_at': startTime.toIso8601String()},
        {'estado': 'omitida'},
        {
          'estado': 'en_visita',
          'llegada_real_at': startTime
              .add(const Duration(minutes: 20))
              .toIso8601String(),
        },
      ],
    );
    final e = JourneyExecution.fromMap(row);
    final now = startTime.add(const Duration(hours: 1));
    expect(e.estimatedEnd(now), now);
    row['estado'] = 'finalizada';
    row['fin_real_at'] = now.toIso8601String();
    final closed = JourneyExecution.fromMap(row);
    expect(closed.elapsed(now.add(const Duration(days: 1)))!.inMinutes, 60);
    expect(closed.estimatedEnd(now), now);
  });
  test('recupera ejecución, comparte consulta y mantiene la misma clave tras timeout', () async {
    final repo = _Repo()..pending = Completer<ExecutionReading>();
    final model = JourneyExecutionViewModel(repo);
    addTearDown(model.dispose);
    final a = model.load(), b = model.load();
    expect(repo.loads, 1);
    repo.pending!.complete(repo.reading);
    await Future.wait([a, b]);
    repo.pending = null;
    expect(model.execution!.active, isTrue);
    repo.fail = true;
    await model.act('llegar', stop: 0);
    expect(model.uncertain, isTrue);
    await model.act('omitir', stop: 0);
    expect(
      repo.calls.length,
      1,
      reason: 'No encadena otra acción con resultado incierto',
    );
    repo.fail = false;
    await model.retry();
    expect(repo.calls[0], repo.calls[1]);
    expect(model.execution!.revision, 2);
    expect(model.uncertain, isFalse);
  });
  test(
    'actualizar reconoce una acción confirmada antes de perder conexión',
    () async {
      final repo = _Repo();
      final model = JourneyExecutionViewModel(repo);
      addTearDown(model.dispose);
      await model.load();
      repo.fail = true;
      await model.act('llegar', stop: 0);
      final key = repo.calls.single['p_clave'];
      repo.row!['comandos'] = {key: {}};
      repo.row!['revision'] = 2;
      await model.load(id: 'execution');
      expect(model.uncertain, isFalse);
      expect(model.execution!.revision, 2);
    },
  );
  test(
    'reintenta inicio con UUID estable y recupera ejecución después de reabrir',
    () async {
      final repo = _Repo()..fail = true;
      final first = JourneyExecutionViewModel(repo);
      await first.start(journeyId: 'plan');
      repo.fail = false;
      await first.retry();
      expect(repo.calls[0], repo.calls[1]);
      first.dispose();
      final next = JourneyExecutionViewModel(repo);
      addTearDown(next.dispose);
      await next.load();
      expect(next.execution!.id, 'execution');
    },
  );
  testWidgets(
    'panel conserva llegada/salida y confirma cancelación, sin teselas',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repo();
      final model = JourneyExecutionViewModel(repo);
      addTearDown(model.dispose);
      await model.load();
      await tester.pumpWidget(
        MaterialApp(home: JourneyExecutionView(model: model, showTiles: false)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await revealPanel(tester, find.text('Llegué'));
      await tester.tap(find.text('Llegué'));
      await tester.pumpAndSettle();
      expect(repo.calls.last['p_accion'], 'llegar');
      expect(find.text('Registrar salida'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Llegué'), findsNothing);
      await tester.tap(find.byTooltip('Opciones del recorrido activo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar recorrido'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cancelar recorrido activo?'), findsOneWidget);
      await tester.tap(find.text('Volver'));
      await tester.pumpAndSettle();
      expect(
        repo.calls.length,
        1,
        reason: 'Cancelar diálogo no envía una acción',
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
