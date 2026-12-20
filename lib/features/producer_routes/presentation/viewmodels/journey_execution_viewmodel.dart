import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../data/models/journey_schedule.dart';
import '../../data/repositories/journey_schedule_repository.dart';

class JourneyExecutionViewModel extends ChangeNotifier {
  JourneyExecutionViewModel(this.repository);
  final JourneyScheduleRepository repository;
  JourneyExecution? execution;
  bool loading = false, saving = false, unavailable = false, _disposed = false;
  String? error;
  Map<String, dynamic>? _pending;
  bool _pendingStart = false;
  Future<void>? _loadRequest;
  final _elapsed = Stopwatch();
  DateTime? _serverTime;
  DateTime get now =>
      (_serverTime ?? DateTime.now().toUtc()).add(_elapsed.elapsed);
  bool get uncertain => _pending != null;
  bool get closing => ['finalizar', 'cancelar'].contains(_pending?['p_accion']);

  void _accept(ExecutionReading value) {
    execution = value.execution;
    _serverTime = value.serverTime;
    _elapsed.reset();
    _elapsed.start();
    unavailable = false;
    if (_pending != null &&
        execution?.commandKeys.contains(_pending!['p_clave']) == true) {
      _pending = null;
    }
  }

  Future<void> load({String? id}) =>
      _loadRequest ??= _load(id).whenComplete(() => _loadRequest = null);
  Future<void> _load(String? id) async {
    loading = true;
    error = null;
    _notify();
    try {
      final reading = await repository.execution(
        id: id ?? (_pendingStart ? null : _pending?['p_id'] as String?),
      );
      if (!_disposed) _accept(reading);
    } on SchedulingUnavailable {
      unavailable = true;
      error =
          'La ejecución manual está pendiente de habilitación en el servidor.';
    } catch (e) {
      error = e is StateError
          ? e.message.toString()
          : 'Sin conexión. No se pudo actualizar la ejecución.';
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> start({String? journeyId, String? executionId}) async {
    if (saving || uncertain) return;
    _pendingStart = true;
    _pending = {
      'p_clave': const Uuid().v4(),
      'p_recorrido': journeyId,
      'p_ejecucion': executionId,
    };
    await retry();
  }

  Future<void> act(String action, {int? stop, String? reason}) async {
    final e = execution;
    if (saving || uncertain || e == null || !e.active) return;
    _pendingStart = false;
    _pending = {
      'p_id': e.id,
      'p_clave': const Uuid().v4(),
      'p_revision': e.revision,
      'p_accion': action,
      'p_orden': stop,
      'p_motivo': reason,
    };
    await retry();
  }

  Future<void> retry() async {
    if (saving || _pending == null) return;
    saving = true;
    error = null;
    _notify();
    try {
      final reading = await (_pendingStart
          ? repository.startExecution(_pending!)
          : repository.operateExecution(_pending!));
      if (!_disposed) {
        _accept(reading);
        _pending = null;
      }
    } on SchedulingUnavailable {
      unavailable = true;
      _pending = null;
      error =
          'La ejecución manual está pendiente de habilitación en el servidor.';
    } on StateError catch (e) {
      _pending = null; // rechazo confirmado: no es un resultado de red incierto
      await load(id: execution?.id);
      error = e.message.toString();
    } catch (_) {
      error = 'No se confirmó la acción. Reintenta o actualiza; no se repetirá el registro.';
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
    _elapsed.stop();
    super.dispose();
  }
}
