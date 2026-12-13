import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../data/models/journey_schedule.dart';
import '../../data/repositories/journey_schedule_repository.dart';
import '../../data/repositories/journey_sharing_repository.dart';
import 'journey_sharing_viewmodel.dart';
import 'journey_tracking_viewmodel.dart';

/// El GPS pertenece a la sesión, no a una pantalla ni a su TickerMode.
class JourneyForegroundSession with WidgetsBindingObserver {
  JourneyForegroundSession({
    JourneyTrackingViewModel? tracking,
    JourneyScheduleRepository? repository,
    JourneySharingRepository? sharingRepository,
  }) : gps = tracking ?? JourneyTrackingViewModel(),
       _repository = repository ?? JourneyScheduleRepository() {
    sharing = JourneySharingViewModel(
      sharingRepository ?? JourneySharingRepository(),
      gps,
    );
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }
  final JourneyTrackingViewModel gps;
  late final JourneySharingViewModel sharing;
  final JourneyScheduleRepository _repository;
  String? account;
  JourneyExecution? _execution;
  Timer? _refresh;
  int _revision = 0;
  ({int revision, Future<void> future})? _pending;
  bool _foreground = true, _disposed = false, _closing = false;

  void setAccount(String? value) {
    if (_disposed || account == value) return;
    account = value;
    _revision++;
    _execution = null;
    _closing = false;
    _sync();
    if (value != null && _foreground) refresh();
  }

  void update(
    JourneyExecution? execution, {
    required String? owner,
    bool closing = false,
  }) {
    if (_disposed || owner == null || owner != account) return;
    // Consultar un historial u otra pantalla no sustituye la ejecución activa.
    if (_execution?.active == true &&
        execution?.id != _execution?.id &&
        execution?.active != true) {
      return;
    }
    if (execution != null &&
        execution.id == _execution?.id &&
        execution.revision < _execution!.revision) {
      return;
    }
    _revision++;
    _execution = execution;
    _closing = closing;
    _sync();
  }

  Future<void> refresh() {
    final revision = _revision, owner = account;
    if (_disposed || !_foreground || owner == null || _closing) {
      return Future.value();
    }
    if (_pending?.revision == revision) return _pending!.future;
    late final Future<void> request;
    request = _read(revision, owner).whenComplete(() {
      if (identical(_pending?.future, request)) _pending = null;
    });
    _pending = (revision: revision, future: request);
    return request;
  }

  Future<void> _read(int revision, String owner) async {
    try {
      final reading = await _repository.execution();
      if (_disposed ||
          revision != _revision ||
          owner != account ||
          !_foreground) {
        return;
      }
      _execution = reading.execution;
      _sync();
    } catch (_) {
      // Una desconexión no cancela el recorrido privado ya recuperado.
    }
  }

  void _sync() {
    final enabled = !_disposed && account != null && _foreground && !_closing;
    gps.configure(_execution, foreground: enabled);
    sharing.configure(_execution, foreground: enabled);
    _refresh?.cancel();
    _refresh = enabled && _execution?.active == true
        ? Timer(const Duration(seconds: 30), () async {
            await refresh();
            if (!_disposed) _sync();
          })
        : null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _revision++;
    _sync();
    if (_foreground) refresh();
  }

  void dispose() {
    _disposed = true;
    _revision++;
    WidgetsBinding.instance.removeObserver(this);
    _refresh?.cancel();
    sharing.dispose();
    gps.dispose();
  }
}
