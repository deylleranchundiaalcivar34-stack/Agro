import 'package:flutter/foundation.dart';

import '../../data/models/journey_schedule.dart';
import '../../data/repositories/journey_schedule_repository.dart';

class JourneySchedulesViewModel extends ChangeNotifier {
  JourneySchedulesViewModel(this.repository);
  final JourneyScheduleRepository repository;
  List<JourneySchedule> schedules = [];
  List<JourneyExecution> executions = [];
  bool loading = false, saving = false, unavailable = false, _disposed = false;
  String? error;
  Future<void>? _pending;
  Future<void> load() =>
      _pending ??= _load().whenComplete(() => _pending = null);
  Future<void> _load() async {
    loading = true;
    error = null;
    _notify();
    try {
      final data = await repository.load();
      if (!_disposed) {
        schedules = data.schedules;
        executions = data.executions;
        unavailable = false;
      }
    } on SchedulingUnavailable {
      unavailable = true;
    } catch (_) {
      error = 'No se pudo actualizar la programación. Reintenta.';
    } finally {
      loading = false;
      _notify();
    }
  }

  JourneySchedule? get next {
    final rows =
        schedules
            .where(
              (s) =>
                  s.state == 'activa' &&
                  s.next != null &&
                  s.next!.isAfter(DateTime.now()),
            )
            .toList()
          ..sort((a, b) => a.next!.compareTo(b.next!));
    return rows.firstOrNull;
  }

  Future<List<String>?> save(
    JourneySchedule schedule, {
    bool acceptConflicts = false,
  }) async {
    if (saving) return null;
    saving = true;
    error = null;
    _notify();
    try {
      final conflicts = await repository.save(
        schedule,
        acceptConflicts: acceptConflicts,
      );
      if (conflicts.isEmpty) await load();
      return conflicts;
    } on SchedulingUnavailable {
      error = 'La programación aún no está habilitada en el servidor.';
    } catch (e) {
      error = e is StateError
          ? e.message.toString()
          : 'No se confirmó el guardado. Reintenta sin cambiar los datos.';
    } finally {
      saving = false;
      _notify();
    }
    return null;
  }

  Future<void> changeState(JourneySchedule schedule, String state) async {
    if (saving) return;
    saving = true;
    error = null;
    _notify();
    try {
      await repository.changeState(schedule, state);
      await load();
    } catch (e) {
      error = e is StateError
          ? e.message.toString()
          : 'No se pudo actualizar la programación.';
    } finally {
      saving = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
