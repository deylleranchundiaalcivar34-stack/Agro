import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:uuid/uuid.dart';

import '../../data/models/journey_schedule.dart';
import '../../data/models/shared_journey.dart';
import '../../data/repositories/journey_sharing_repository.dart';
import '../../data/repositories/journey_schedule_repository.dart';
import 'journey_tracking_viewmodel.dart';

class JourneySharingViewModel extends ChangeNotifier {
  JourneySharingViewModel(
    this.repository,
    this.gps, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    gps.addListener(_gpsChanged);
  }
  final JourneySharingRepository repository;
  final JourneyTrackingViewModel gps;
  final DateTime Function() _clock;
  JourneyShareAuthorization? authorization;
  JourneyExecution? _execution;
  Timer? _timer;
  StreamSubscription<JourneySharingSignal>? _events;
  bool _foreground = false,
      _disposed = false,
      _loaded = false,
      _busy = false,
      _loading = false,
      _claiming = false;
  bool saving = false, unavailable = false, locallyBlocked = true;
  String? error, _session;
  int? _sessionVersion;
  int _generation = 0;
  int _executionGeneration = 0;
  LatLng? _lastPoint;
  DateTime? _lastSent, _lastAttempt;
  bool get sharingLocation =>
      authorization?.location == true && !locallyBlocked;
  Future<void> configure(
    JourneyExecution? e, {
    required bool foreground,
  }) async {
    if (e?.id != _execution?.id) {
      _executionGeneration++;
      _stop();
      authorization = null;
      _loaded = false;
      locallyBlocked = true;
    }
    _execution = e;
    final resumed = foreground && !_foreground;
    _foreground = foreground;
    if (!foreground || e?.active != true) {
      _stop();
      return;
    }
    if (!_loaded || resumed) await refresh();
    if (_disposed ||
        !_foreground ||
        _execution?.id != e?.id ||
        _execution?.active != true) {
      return;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 12), (_) {
      if (!_loaded) {
        refresh().then((_) {
          _publish();
        });
      } else {
        _publish();
      }
    });
    _listen();
    _publish();
  }

  Future<void> refresh() async {
    if (_disposed || _loading || _execution == null) return;
    _loading = true;
    final id = _execution!.id, token = _generation;
    try {
      final value = await repository.authorization(id);
      if (_disposed || token != _generation) return;
      if (authorization?.version != value?.version) _stopSession();
      authorization = value;
      _loaded = true;
      unavailable = false;
      error = null;
      _listen();
    } on SchedulingUnavailable {
      _stopSession();
      unavailable = true;
      _loaded = true;
      authorization = null;
    } catch (_) {
      _loaded = false;
      error = 'No se pudo confirmar la autorización para compartir.';
      _stopSession();
    } finally {
      _loading = false;
      _notify();
    }
  }

  void _listen() {
    if (_events != null || !_foreground || authorization == null) return;
    _events = repository.changes().listen((event) {
      if (event.disconnected) {
        _stopSession();
        error = 'Realtime desconectado. Verifica la autorización antes de compartir.';
        _loaded = false;
        _notify();
        return;
      }
      if (event.id == authorization?.id &&
          event.version != authorization?.version) {
        _stopSession();
        refresh().then((_) {
          _publish();
        });
      }
    });
  }

  Future<void> location(bool enabled) async {
    final a = authorization, e = _execution;
    if (a == null || e == null || saving) return;
    if (!enabled) locallyBlocked = true;
    _stopSession();
    final generation = _executionGeneration;
    saving = true;
    error = null;
    _notify();
    try {
      final updated = await repository.save(
        e.id,
        version: a.version,
        active: a.active,
        location: enabled,
        title: a.title,
        points: a.selection,
      );
      if (_disposed ||
          generation != _executionGeneration ||
          _execution?.id != e.id ||
          (authorization?.version ?? 0) > updated.version) {
        return;
      }
      authorization = updated;
      locallyBlocked = !enabled;
      _loaded = true;
    } catch (_) {
      if (_disposed || generation != _executionGeneration) return;
      error = 'No se confirmó el cambio. El envío está detenido; la última ubicación caduca en hasta 35 segundos.';
      locallyBlocked = true;
    } finally {
      saving = false;
      _notify();
      if (!locallyBlocked) _publish();
    }
  }

  void blockLocationSharing() {
    locallyBlocked = true;
    _stopSession();
    _notify();
  }

  void _gpsChanged() {
    if (!gps.fresh) {
      if (_session != null || _claiming) _stopSession();
    } else {
      _publish();
    }
  }

  Future<void> _publish() async {
    if (_disposed ||
        _busy ||
        saving ||
        !_foreground ||
        _execution?.active != true ||
        !gps.fresh ||
        !sharingLocation ||
        authorization?.active != true) {
      return;
    }
    final now = _clock();
    if (_lastAttempt != null &&
        now.difference(_lastAttempt!) < const Duration(seconds: 12)) {
      return;
    }
    if (_lastPoint != null &&
        const Distance()(_lastPoint!, gps.position!) < 15 &&
        _lastSent != null &&
        now.difference(_lastSent!) < const Duration(seconds: 24)) {
      return;
    }
    _lastAttempt = now;
    _busy = true;
    final generation = _generation, e = _execution!.id, a = authorization!;
    try {
      if (!_loaded) {
        await refresh();
        return;
      }
      if (_session == null) {
        final session = const Uuid().v4();
        _claiming = true;
        try {
          if (!await repository.session(e, a.version, session, true)) {
            throw StateError('Autorización o sesión no vigente.');
          }
        } finally {
          _claiming = false;
        }
        if (_disposed || generation != _generation || !_foreground) {
          await repository.session(e, a.version, session, false);
          return;
        }
        _session = session;
        _sessionVersion = a.version;
      }
      if (!gps.fresh) return;
      final point = gps.position!, captured = gps.sampleTime!;
      final accepted = await repository.position(
        e,
        a.version,
        _session!,
        point.latitude,
        point.longitude,
        gps.accuracy!,
        captured,
      );
      if (_disposed || generation != _generation) return;
      if (!accepted) {
        _stopSession();
        _loaded = false;
        await refresh();
      } else {
        _lastPoint = point;
        _lastSent = _clock();
        _lastAttempt = _clock();
        error = null;
      }
    } catch (_) {
      if (!_disposed && generation == _generation) {
        _stopSession();
        _loaded = false;
        error = 'No se envió la ubicación. Sin conexión o autorización vigente; se revalidará antes de reintentar.';
      }
    } finally {
      _busy = false;
      _notify();
    }
  }

  void _stopSession() {
    _generation++;
    final session = _session, version = _sessionVersion, id = _execution?.id;
    _session = null;
    _sessionVersion = null;
    _lastPoint = null;
    _lastSent = null;
    if (session != null && version != null && id != null) {
      repository
          .session(id, version, session, false)
          .catchError((Object _) => false);
    }
  }

  void _stop() {
    _stopSession();
    _timer?.cancel();
    _timer = null;
    _events?.cancel();
    _events = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    gps.removeListener(_gpsChanged);
    _stop();
    super.dispose();
  }
}

class SharedJourneysViewModel extends ChangeNotifier {
  SharedJourneysViewModel(this.repository, {this.producerId});
  final JourneySharingRepository repository;
  final String? producerId;
  List<SharedJourney> rows = [];
  bool loading = false, unavailable = false, _disposed = false, _active = false;
  bool accessDenied = false;
  bool hasLoaded = false;
  String? error;
  DateTime? _serverTime;
  final _elapsed = Stopwatch();
  Timer? _timer, _debounce, _expiry, _cacheExpiry;
  StreamSubscription<JourneySharingSignal>? _events;
  Future<void>? _pending;
  int _epoch = 0;
  DateTime get now =>
      (_serverTime ?? DateTime.now().toUtc()).add(_elapsed.elapsed);
  Future<void> load() {
    if (_pending != null) return _pending!;
    final request = _load();
    _pending = request;
    request.whenComplete(() {
      if (identical(_pending, request)) _pending = null;
    });
    return request;
  }

  Future<void> _load() async {
    loading = true;
    _notify();
    final epoch = _epoch;
    final requestTime = Stopwatch()..start();
    try {
      final data = await repository.list();
      if (_disposed || epoch != _epoch) return;
      rows = [
        for (final r in data['recorridos'])
          SharedJourney(Map<String, dynamic>.from(r)),
      ];
      if (producerId != null) {
        rows = rows
            .where(
              (r) =>
                  r.producerId == producerId &&
                  (r.state == 'programada' || r.state == 'en_curso') &&
                  r.points.isNotEmpty,
            )
            .toList();
      }
      _serverTime = DateTime.parse(data['servidor_at'])
          .add(requestTime.elapsed);
      _elapsed.reset();
      _elapsed.start();
      _scheduleExpiry();
      _cacheExpiry?.cancel();
      final remaining = const Duration(seconds: 30) - requestTime.elapsed;
      _cacheExpiry = Timer(
        remaining.isNegative ? Duration.zero : remaining,
        () {
          rows = [];
          _notify();
        },
      );
      unavailable = false;
      accessDenied = false;
      error = null;
    } on SchedulingUnavailable {
      if (_disposed || epoch != _epoch) return;
      rows = [];
      _expiry?.cancel();
      _cacheExpiry?.cancel();
      unavailable = true;
      accessDenied = false;
      error = null;
    } on JourneySharingAccessDenied {
      accessDenied = true;
      if (_disposed || epoch != _epoch) return;
      rows = [];
      _expiry?.cancel();
      _cacheExpiry?.cancel();
      unavailable = false;
      error = 'Tu cuenta no tiene permiso para consultar estos recorridos. La consulta pública requiere acceso de comprador.';
    } catch (_) {
      if (_disposed || epoch != _epoch) return;
      unavailable = false;
      accessDenied = false;
      rows = [];
      _expiry?.cancel();
      _cacheExpiry?.cancel();
      error = 'Sin conexión o acceso. No se muestran ubicaciones almacenadas.';
    } finally {
      requestTime.stop();
      if (epoch == _epoch) {
        loading = false;
        hasLoaded = true;
      }
      _notify();
    }
  }

  void visible(bool value) {
    if (value == _active) return;
    _active = value;
    if (!value) {
      _epoch++;
      hasLoaded = false;
      _pending = null;
      _events?.cancel();
      _events = null;
      _timer?.cancel();
      _timer = null;
      _debounce?.cancel();
      _expiry?.cancel();
      _cacheExpiry?.cancel();
      rows = [];
      return;
    }
    load();
    _events = repository.changes().listen((event) {
      if (event.disconnected) {
        _epoch++;
        _pending = null;
        loading = false;
        _expiry?.cancel();
        _cacheExpiry?.cancel();
        rows = [];
        error = 'Realtime desconectado. Actualiza para consultar el estado vigente.';
        _notify();
      } else {
        if (event.revoked) {
          _epoch++;
          _pending = null;
          rows.removeWhere((r) => r.id == event.id);
          _scheduleExpiry();
          _notify();
        }
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 120), load);
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      load();
    });
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    if (_disposed || !_active) return;
    final times =
        rows
            .map((r) => r.expires)
            .whereType<DateTime>()
            .where((t) => t.isAfter(now))
            .toList()
          ..sort();
    if (times.isEmpty) return;
    final delay = times.first.difference(now);
    _expiry = Timer(delay.isNegative ? Duration.zero : delay, () {
      _notify();
      _scheduleExpiry();
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _events?.cancel();
    _timer?.cancel();
    _debounce?.cancel();
    _elapsed.stop();
    _expiry?.cancel();
    _cacheExpiry?.cancel();
    super.dispose();
  }
}
