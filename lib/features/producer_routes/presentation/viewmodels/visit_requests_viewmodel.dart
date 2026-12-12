import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/models/visit_request.dart';
import '../../data/repositories/visit_requests_repository.dart';
import '../../data/repositories/journey_schedule_repository.dart';

class VisitRequestsViewModel extends ChangeNotifier {
  VisitRequestsViewModel(this.repository, {this.selectedId});
  final VisitRequestsRepository repository;
  final String? selectedId;
  List<VisitRequest> rows = [];
  bool loading = false, busy = false, unavailable = false;
  bool _disposed = false, _visible = false, _reload = false;
  String? error, realtimeError;
  StreamSubscription<void>? _events;
  void visible(bool value) {
    if (_disposed || _visible == value) return;
    _visible = value;
    if (!value) {
      _events?.cancel();
      _events = null;
      return;
    }
    _events = repository.changes().listen(
      (_) {
        realtimeError = null;
        load();
      },
      onError: (Object _) {
        realtimeError = 'Sin conexión en tiempo real. Actualiza la lista para comprobar cambios.';
        _notify();
      },
    );
    load();
  }

  Future<void> load() async {
    if (_disposed) return;
    if (loading || busy) {
      _reload = true;
      return;
    }
    loading = true;
    error = null;
    _notify();
    try {
      final result = await repository.list(id: selectedId);
      if (_disposed) return;
      rows = result;
      unavailable = false;
    } on SchedulingUnavailable {
      unavailable = true;
    } catch (_) {
      error =
          'No se pudieron actualizar las solicitudes. Reintenta con conexión.';
    } finally {
      loading = false;
      _notify();
      if (_reload && !_disposed) {
        _reload = false;
        unawaited(load());
      }
    }
  }

  Future<bool> run(Future<void> Function() operation) async {
    if (_disposed || busy || loading) return false;
    busy = true;
    error = null;
    _notify();
    var success = false;
    try {
      await operation();
      success = true;
    } on SchedulingUnavailable {
      unavailable = true;
      error =
          'Las solicitudes están pendientes de habilitación en el servidor.';
    } on StateError catch (e) {
      error = e.message.toString();
    } catch (_) {
      error = 'No se confirmó la operación. Actualiza antes de reintentar.';
    } finally {
      busy = false;
      final message = error;
      await load();
      if (!_disposed && message != null) error = message;
      _notify();
    }
    return success;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _events?.cancel();
    super.dispose();
  }
}
