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
  });
  final String id, state;
  final DateTime departure, end;
  final ProducerJourney plan;
  factory JourneyExecution.fromMap(Map<String, dynamic> row) =>
      JourneyExecution(
        id: row['id_ejecucion'],
        departure: DateTime.parse(row['salida_at']),
        end: DateTime.parse(row['fin_estimado_at']),
        state: row['estado'],
        plan: ProducerJourney.fromMap(Map<String, dynamic>.from(row['plan'])),
      );
}

class JourneySchedulesData {
  JourneySchedulesData(this.schedules, this.executions);
  final List<JourneySchedule> schedules;
  final List<JourneyExecution> executions;
}
