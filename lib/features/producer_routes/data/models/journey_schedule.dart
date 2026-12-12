import 'producer_journey.dart';

/// Wall-clock values for continental Ecuador; UTC storage remains authoritative.
class EcuadorClock {
  static DateTime wall(DateTime instant) =>
      instant.toUtc().subtract(const Duration(hours: 5));
  static DateTime instant(DateTime date, int hour, int minute) => DateTime.utc(
    date.year,
    date.month,
    date.day,
    hour,
    minute,
  ).add(const Duration(hours: 5));
  static String date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  static String format(DateTime? instant) {
    if (instant == null) return 'Sin próxima salida';
    final d = wall(instant);
    return '${date(d)} · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}

class JourneySchedule {
  JourneySchedule({
    required this.id,
    required this.journeyId,
    required this.kind,
    required this.start,
    required this.hour,
    required this.minute,
    required this.days,
    this.end,
    this.version,
    this.state = 'activa',
    this.next,
    this.plan,
  });
  final String id, journeyId, kind, state;
  final DateTime start;
  final DateTime? end, next;
  final int hour, minute;
  final List<int> days;
  final int? version;
  final ProducerJourney? plan;
  factory JourneySchedule.fromMap(Map<String, dynamic> row) {
    final time = (row['hora_salida'] as String).split(':');
    return JourneySchedule(
      id: row['id_programacion'],
      journeyId: row['id_recorrido'],
      kind: row['tipo'],
      state: row['estado'],
      start: DateTime.parse(row['fecha_inicio']),
      end: DateTime.tryParse(row['fecha_fin'] ?? ''),
      hour: int.parse(time[0]),
      minute: int.parse(time[1]),
      days: List<int>.from(row['dias']),
      version: row['version'],
      next: DateTime.tryParse(row['proxima_salida'] ?? ''),
      plan: ProducerJourney.fromMap(Map<String, dynamic>.from(row['plan'])),
    );
  }
  Map<String, dynamic> params({bool acceptConflicts = false}) => {
    'p_id': id,
    'p_recorrido': journeyId,
    'p_tipo': kind,
    'p_inicio': EcuadorClock.date(start),
    'p_fin': end == null ? null : EcuadorClock.date(end!),
    'p_dias': days,
    'p_hora':
        '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}:00',
    'p_version': version,
    'p_aceptar_conflictos': acceptConflicts,
  };
}

class JourneyExecution {
  JourneyExecution({
    required this.id,
    required this.departure,
    required this.end,
    required this.state,
    required this.plan,
    this.startedAt,
    this.finishedAt,
    this.revision = 0,
    this.actualStops = const [],
    this.commandKeys = const {},
    this.scheduleId,
    this.scheduleVersion = 1,
  });
  final String id, state;
  final String? scheduleId;
  final int scheduleVersion;
  final DateTime departure, end;
  final ProducerJourney plan;
  final DateTime? startedAt, finishedAt;
  final int revision;
  final List<ExecutionStop> actualStops;
  final Set<String> commandKeys;
  bool get active => state == 'en_curso';
  int get resolved => actualStops.where((s) => s.resolved).length;
  int? get nextStop {
    final i = actualStops.indexWhere((s) => !s.resolved);
    return i < 0 ? null : i;
  }

  Duration? elapsed(DateTime now) =>
      startedAt == null ? null : (finishedAt ?? now).difference(startedAt!);

  List<DateTime> get plannedArrivals {
    var cursor = departure;
    final arrivals = <DateTime>[];
    final legs = plan.calculation?.legs;
    for (var i = 0; i < plan.stops.length; i++) {
      if (i > 0 && legs != null && i <= legs.length) {
        cursor = cursor.add(
          Duration(milliseconds: (legs[i - 1].durationSeconds * 1000).round()),
        );
      }
      arrivals.add(cursor);
      if (i > 0) {
        cursor = cursor.add(Duration(minutes: plan.stops[i].visitMinutes));
      }
    }
    return arrivals;
  }

  /// Usa los tramos guardados. Omitir una visita no inventa una ruta alternativa.
  List<DateTime> estimatedArrivals(DateTime now) {
    var cursor = startedAt ?? departure;
    final arrivals = <DateTime>[];
    final legs = plan.calculation?.legs;
    for (var i = 0; i < plan.stops.length; i++) {
      if (i > 0 && legs != null && i <= legs.length) {
        cursor = cursor.add(
          Duration(milliseconds: (legs[i - 1].durationSeconds * 1000).round()),
        );
      }
      final actual = i < actualStops.length ? actualStops[i] : null;
      if (actual?.arrivedAt != null) {
        cursor = actual!.arrivedAt!;
      } else if (i == nextStop && active && cursor.isBefore(now)) {
        cursor = now;
      }
      arrivals.add(cursor);
      if (actual?.departedAt != null) {
        cursor = actual!.departedAt!;
      } else if (actual?.state != 'omitida') {
        cursor = cursor.add(
          Duration(minutes: i == 0 ? 0 : plan.stops[i].visitMinutes),
        );
        if (actual?.state == 'en_visita' && active && cursor.isBefore(now)) {
          cursor = now;
        }
      }
    }
    return arrivals;
  }

  DateTime estimatedEnd(DateTime now) {
    if (finishedAt != null) return finishedAt!;
    final arrivals = estimatedArrivals(now);
    if (arrivals.isEmpty) return end;
    final last = actualStops.lastOrNull;
    final estimate =
        last?.departedAt ??
        arrivals.last.add(
          Duration(
            minutes: last?.state == 'omitida'
                ? 0
                : plan.stops.last.visitMinutes,
          ),
        );
    return active && last?.state == 'en_visita' && estimate.isBefore(now)
        ? now
        : estimate;
  }

  factory JourneyExecution.fromMap(Map<String, dynamic> row) =>
      JourneyExecution(
        id: row['id_ejecucion'],
        scheduleId: row['id_programacion'],
        scheduleVersion: row['version'] ?? 1,
        departure: DateTime.parse(row['salida_at']),
        end: DateTime.parse(row['fin_estimado_at']),
        state: row['estado'],
        plan: ProducerJourney.fromMap(Map<String, dynamic>.from(row['plan'])),
        startedAt: DateTime.tryParse(row['inicio_real_at'] ?? ''),
        finishedAt: DateTime.tryParse(row['fin_real_at'] ?? ''),
        revision: row['revision'] ?? 0,
        actualStops: List.unmodifiable([
          for (final s in row['paradas_reales'] as List? ?? [])
            ExecutionStop.fromMap(Map<String, dynamic>.from(s)),
        ]),
        commandKeys: Set.unmodifiable(
          (row['comandos'] as Map? ?? {}).keys.cast<String>(),
        ),
      );
}

class ExecutionStop {
  const ExecutionStop({
    required this.state,
    this.arrivedAt,
    this.departedAt,
    this.visitSeconds,
    this.reason,
  });
  final String state;
  final DateTime? arrivedAt, departedAt;
  final double? visitSeconds;
  final String? reason;
  bool get resolved =>
      ['completada', 'omitida', 'interrumpida'].contains(state);
  factory ExecutionStop.fromMap(Map<String, dynamic> row) => ExecutionStop(
    state: row['estado'],
    arrivedAt: DateTime.tryParse(row['llegada_real_at'] ?? ''),
    departedAt: DateTime.tryParse(row['salida_real_at'] ?? ''),
    visitSeconds: (row['permanencia_segundos'] as num?)?.toDouble(),
    reason: row['motivo'],
  );
}

class ExecutionReading {
  ExecutionReading(this.execution, this.serverTime);
  final JourneyExecution? execution;
  final DateTime serverTime;
  factory ExecutionReading.fromMap(Map<String, dynamic> row) =>
      ExecutionReading(
        row['ejecucion'] == null
            ? null
            : JourneyExecution.fromMap(
                Map<String, dynamic>.from(row['ejecucion']),
              ),
        DateTime.parse(row['servidor_at']),
      );
}

class JourneySchedulesData {
  JourneySchedulesData(this.schedules, this.executions);
  final List<JourneySchedule> schedules;
  final List<JourneyExecution> executions;
}
