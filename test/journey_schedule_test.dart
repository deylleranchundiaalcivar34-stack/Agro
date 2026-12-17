import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_calculation_summary.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/producer_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/journey_schedule.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_schedule_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/journey_schedules_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/journey_schedule_form.dart';

class _Repo extends JourneyScheduleRepository {
  JourneySchedule? saved;
  int loads = 0, saves = 0;
  bool conflict = false, accepted = false, unavailable = false;
  Completer<JourneySchedulesData>? pending;
  @override
  Future<JourneySchedulesData> load() async {
    loads++;
    if (unavailable) throw SchedulingUnavailable();
    return pending?.future ?? JourneySchedulesData([], []);
  }

  @override
  Future<List<String>> save(
    JourneySchedule value, {
    bool acceptConflicts = false,
  }) async {
    saves++;
    saved = value;
    accepted = acceptConflicts;
    return conflict && !acceptConflicts ? ['Otro recorrido'] : [];
  }
}

const journey = ProducerJourney(
  id: 'plan',
  title: 'Ruta semanal',
  status: 'borrador',
  departure: null,
  stops: [],
);
void main() {
  testWidgets(
    'vista previa semanal respeta la hora continental y el límite de fechas',
    (tester) async {
      final repo = _Repo();
      final model = JourneySchedulesViewModel(repo);
      final future = EcuadorClock.wall(
        DateTime.now().add(const Duration(days: 8)),
      );
      final day = DateTime.utc(future.year, future.month, future.day);
      final schedule = JourneySchedule(
        id: 'preview',
        journeyId: 'plan',
        kind: 'semanal',
        start: day,
        end: day,
        hour: 8,
        minute: 30,
        days: [day.weekday],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyScheduleForm(
            journey: journey,
            model: model,
            schedule: schedule,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Próxima salida'), findsOneWidget);
      expect(
        find.text(journeyNaturalTime(EcuadorClock.instant(day, 8, 30))),
        findsOneWidget,
      );
      final chip = find.widgetWithText(
        ChoiceChip,
        ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'][day.weekday - 1],
      );
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(
        find.text('Selecciona una fecha y días disponibles'),
        findsOneWidget,
      );
      expect(repo.saves, 0);
      await tester.pumpWidget(const SizedBox());
      model.dispose();
    },
  );
  testWidgets('programación protege días sin guardar al regresar', (
    tester,
  ) async {
    final model = JourneySchedulesViewModel(_Repo());
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyScheduleForm(journey: journey, model: model),
      ),
    );
    await tester.tap(find.text('Semanal'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('¿Descartar cambios?'), findsOneWidget);
    await tester.tap(find.text('Seguir editando'));
    await tester.pumpAndSettle();
    expect(find.text('Repetir los días'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });
  test('hora continental independiente de la zona del teléfono, incluso al cruzar fecha', () {
    final instant = EcuadorClock.instant(DateTime(2027, 1, 3), 23, 30);
    expect(instant, DateTime.utc(2027, 1, 4, 4, 30));
    expect(EcuadorClock.format(instant), '2027-01-03 · 23:30');
    final schedule = JourneySchedule(
      id: 's',
      journeyId: 'p',
      kind: 'semanal',
      start: DateTime(2027, 1, 3),
      hour: 8,
      minute: 15,
      days: [1, 3],
    );
    expect(schedule.params()['p_hora'], '08:15:00');
    expect(schedule.params()['p_dias'], [1, 3]);
  });
  test(
    'carga concurrente comparte consulta y distingue servidor pendiente',
    () async {
      final r = _Repo()..pending = Completer<JourneySchedulesData>();
      final m = JourneySchedulesViewModel(r);
      final first = m.load(), second = m.load();
      expect(r.loads, 1);
      r.pending!.complete(JourneySchedulesData([], []));
      await Future.wait([first, second]);
      r.unavailable = true;
      await m.load();
      expect(m.unavailable, isTrue);
      expect(m.schedules, isEmpty);
      m.dispose();
    },
  );
  testWidgets('selecciona días y confirma conflictos antes de persistir', (
    tester,
  ) async {
    final r = _Repo()..conflict = true;
    final m = JourneySchedulesViewModel(r);
    addTearDown(m.dispose);
    final start = EcuadorClock.wall(
      DateTime.now().add(const Duration(days: 2)),
    );
    final existing = JourneySchedule(
      id: 'schedule',
      journeyId: 'plan',
      kind: 'semanal',
      start: start,
      hour: 8,
      minute: 0,
      days: [],
      version: 3,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyScheduleForm(
          journey: journey,
          model: m,
          schedule: existing,
        ),
      ),
    );
    await tester.ensureVisible(find.text('Guardar programación'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar programación'));
    await tester.pumpAndSettle();
    expect(find.text('Selecciona al menos un día.'), findsOneWidget);
    expect(r.saves, 0);
    await tester.ensureVisible(find.text('Lun'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lun'));
    await tester.tap(find.text('Mié'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar programación'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar programación'));
    await tester.pumpAndSettle();
    expect(find.text('Posible cruce de horarios'), findsOneWidget);
    expect(r.saves, 1);
    expect(r.accepted, isFalse);
    await tester.tap(find.text('Guardar igualmente'));
    await tester.pumpAndSettle();
    expect(r.saves, 2);
    expect(r.accepted, isTrue);
    expect(r.saved!.days, [1, 3]);
    expect(r.saved!.id, 'schedule');
    expect(r.saved!.version, 3);
    await tester.pumpWidget(const SizedBox());
  });
}
