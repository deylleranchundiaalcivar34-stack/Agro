import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/behavior/device_features.dart';
import '../../data/models/journey_calculation.dart';
import '../../data/models/journey_gps_path.dart';
import '../../data/models/journey_schedule.dart';
import '../../data/repositories/journey_location_source.dart';
import '../../data/repositories/journey_route_repository.dart';

class JourneyTrackingViewModel extends ChangeNotifier {
  JourneyTrackingViewModel({
    JourneyLocationSource? source,
    JourneyRouteRepository? routes,
    DeviceFeatures? features,
    DateTime Function()? clock,
    Future<JourneyGpsPath> Function(JourneyGpsPathRequest)? prepare,
  }) : _source = source ?? JourneyLocationSource(features: features),
       _routes = routes ?? JourneyRouteRepository(),
       _features = features ?? DeviceFeatures.instance,
       _clock = clock ?? DateTime.now,
       _prepare =
           prepare ?? ((value) => compute(prepareJourneyGpsPath, value)) {
    _features.addListener(_preferenceChanged);
  }
  final JourneyLocationSource _source;
  final JourneyRouteRepository _routes;
  final DeviceFeatures _features;
  final DateTime Function() _clock;
  final Future<JourneyGpsPath> Function(JourneyGpsPathRequest) _prepare;
  StreamSubscription<Position>? _positions;
  StreamSubscription<bool>? _services;
  Timer? _watchdog;
  JourneyExecution? _execution;
  JourneyGpsPath? _path, _alternativePath;
  Position? _fix;
  JourneyGpsEstimate? _estimate;
  DateTime? _lastSignal, _lastAccepted, _offSince, _startedAt;
  DateTime? _lastRouteAttempt;
  Future<void> _cleanup = Future.value();
  int _streamEpoch = 0;
  int _generation = 0, _pathGeneration = 0, _request = 0, _offSamples = 0;
  bool _foreground = false,
      _disposed = false,
      _starting = false,
      _wanted = true;
  bool followCamera = true, offRoute = false, recalculating = false;
  bool permissionRequired = false;
  JourneyGpsAccess? accessIssue;
  String? message, routeError;
  JourneyCalculation? alternative;
  LatLng? get position =>
      _fix == null ? null : LatLng(_fix!.latitude, _fix!.longitude);
  double? get accuracy => _fix?.accuracy;
  DateTime? get sampleTime => _fix?.timestamp;
  bool get enabledInApp => _features.isEnabled(DeviceFeature.location);
  bool get running => _positions != null;
  bool get fresh =>
      running &&
      _lastSignal != null &&
      _clock().difference(_lastSignal!) <= const Duration(seconds: 35) &&
      (_fix?.accuracy ?? 1000) <= 60 &&
      message == null;
  JourneyGpsEstimate? get estimate => fresh ? _estimate : null;
  bool get canRecalculate =>
      fresh &&
      !recalculating &&
      _execution?.nextStop != null &&
      _execution!.actualStops[_execution!.nextStop!].state == 'pendiente' &&
      (offRoute || _execution!.nextStop == 0) &&
      (_estimate?.distanceToStop ?? 0) > 20;

  Future<void> configure(
    JourneyExecution? execution, {
    required bool foreground,
  }) async {
    final changed = execution?.id != _execution?.id;
    final nextChanged =
        execution?.nextStop != _execution?.nextStop ||
        (execution?.nextStop != null &&
            _execution?.nextStop != null &&
            execution!.actualStops[execution.nextStop!].state !=
                _execution!.actualStops[_execution!.nextStop!].state);
    _execution = execution;
    _foreground = foreground;
    if (changed) {
      _stop(clear: true);
      _path = null;
      _pathGeneration++;
      _clearAlternative();
      followCamera = true;
      final calculation = execution?.plan.calculation;
      if (calculation != null && execution?.active == true) {
        final generation = _pathGeneration;
        _prepare(
              JourneyGpsPathRequest(
                calculation.route.points,
                calculation.waypoints,
              ),
            )
            .then((value) {
              if (!_disposed && generation == _pathGeneration) {
                _path = value;
                _updateEstimate();
                _notify();
              }
            })
            .catchError((Object _) {
              if (!_disposed && generation == _pathGeneration) {
                routeError = 'No se pudo preparar la estimación local.';
                _notify();
              }
            });
      }
    } else if (nextChanged) {
      _clearAlternative();
    }
    if (execution?.active != true || !foreground || !_wanted || !enabledInApp) {
      _stop(clear: true);
      if (!enabledInApp) {
        message = 'Ubicación desactivada en Seguridad.';
        accessIssue = JourneyGpsAccess.disabledInApp;
        permissionRequired = false;
      }
      _notify();
      return;
    }
    _updateEstimate();
    await _activate();
  }

  void _preferenceChanged() {
    configure(_execution, foreground: _foreground);
  }

  Future<void> retry({bool requestPermission = false}) async {
    _wanted = true;
    _stop(clear: true);
    await _activate(request: requestPermission);
  }

  Future<void> _activate({bool request = false}) async {
    if (_disposed ||
        _positions != null ||
        _starting ||
        !_foreground ||
        !_wanted ||
        !enabledInApp ||
        _execution?.active != true) {
      return;
    }
    final generation = _generation;
    _starting = true;
    try {
      await _cleanup;
      if (_disposed || generation != _generation) return;
      final access = await _source.access(request: request);
      if (_disposed || generation != _generation) return;
      accessIssue = access == JourneyGpsAccess.allowed ? null : access;
      if (access == JourneyGpsAccess.disabledInApp) {
        message = 'Ubicación desactivada en Seguridad.';
        return;
      }
      if (access == JourneyGpsAccess.denied ||
          access == JourneyGpsAccess.deniedForever) {
        permissionRequired = true;
        message = access == JourneyGpsAccess.deniedForever
            ? 'Permiso de ubicación bloqueado. Revísalo en Seguridad.'
            : 'Activa el permiso de ubicación para seguir tu recorrido.';
        return;
      }
      permissionRequired = false;
      _services ??= _source.services().listen(
        (enabled) {
          if (_disposed ||
              generation != _generation ||
              !_foreground ||
              !enabledInApp) {
            return;
          }
          if (!enabled) {
            _cancelPositions();
            _lastSignal = null;
            _estimate = null;
            message = 'GPS del teléfono apagado. Actívalo y reintenta.';
            _notify();
          } else {
            _activate();
          }
        },
        onError: (Object _) {
          /* La lectura de posiciones conserva su control de error. */
        },
      );
      if (access == JourneyGpsAccess.serviceOff) {
        message = 'GPS del teléfono apagado. Actívalo y reintenta.';
        return;
      }
      message = 'Buscando una ubicación precisa…';
      _startedAt = _clock();
      final stream = ++_streamEpoch;
      _positions = _source.positions().listen(
        (value) {
          if (generation == _generation && stream == _streamEpoch && _wanted) {
            _receive(value);
          }
        },
        onError: (Object _) {
          if (_disposed ||
              generation != _generation ||
              stream != _streamEpoch) {
            return;
          }
          _cancelPositions();
          _lastSignal = null;
          _estimate = null;
          message = 'Se interrumpió el GPS o cambió el permiso. Reintenta.';
          _notify();
        },
        onDone: () {
          if (_disposed ||
              generation != _generation ||
              stream != _streamEpoch) {
            return;
          }
          _positions = null;
          _lastSignal = null;
          _watchdog?.cancel();
          _watchdog = null;
          if (!_disposed && _foreground && _execution?.active == true) {
            message = 'GPS sin actualizaciones. Reintenta.';
            _notify();
          }
        },
      );
      _watchdog ??= Timer.periodic(
        const Duration(seconds: 5),
        (_) => checkFreshness(),
      );
    } catch (_) {
      if (!_disposed && generation == _generation) {
        message = 'No se pudo iniciar el GPS. Revisa los permisos y reintenta.';
      }
    } finally {
      if (generation == _generation) {
        _starting = false;
        _notify();
      }
    }
  }

  void _receive(Position value) {
    if (_disposed ||
        !_foreground ||
        !enabledInApp ||
        _execution?.active != true) {
      return;
    }
    final now = _clock();
    if (!value.latitude.isFinite ||
        !value.longitude.isFinite ||
        value.latitude.abs() > 90 ||
        value.longitude.abs() > 180 ||
        now.difference(value.timestamp) > const Duration(seconds: 35) ||
        value.timestamp.difference(now) > const Duration(seconds: 10) ||
        (_fix != null && value.timestamp.isBefore(_fix!.timestamp))) {
      return;
    }
    if (!value.accuracy.isFinite || value.accuracy < 0 || value.accuracy > 60) {
      if (message != 'Señal GPS imprecisa. Espera una mejor ubicación.') {
        message = 'Señal GPS imprecisa. Espera una mejor ubicación.';
        _notify();
      }
      return;
    }
    _lastSignal = now;
    final recovered = message != null;
    message = null;
    final point = LatLng(value.latitude, value.longitude);
    final elapsed = _lastAccepted == null
        ? const Duration(days: 1)
        : now.difference(_lastAccepted!);
    final moved = position == null
        ? double.infinity
        : const Distance()(position!, point);
    if (_fix != null &&
        elapsed < const Duration(seconds: 8) &&
        (elapsed < const Duration(milliseconds: 1500) ||
            moved < math.max(5, value.accuracy * .4))) {
      if (recovered) _notify();
      return;
    }
    _fix = value;
    _lastAccepted = now;
    _updateEstimate(sample: true);
    _notify();
  }

  void checkFreshness() {
    if (_positions == null) return;
    if (_clock().difference(_lastSignal ?? _startedAt ?? _clock()) >
        const Duration(seconds: 35)) {
      final text =
          'Ubicación sin actualizar. Las estimaciones GPS están pausadas.';
      if (message != text) {
        message = text;
        _notify();
      }
    }
  }

  void _updateEstimate({bool sample = false}) {
    final e = _execution, fix = _fix, path = _alternativePath ?? _path;
    final next = e?.nextStop;
    if (e == null || !e.active || fix == null || next == null) {
      _estimate = null;
      return;
    }
    final point = position!, target = e.plan.stops[next].point;
    final direct = const Distance()(point, target);
    final speed =
        ((e.plan.calculation?.route.distanceMeters ?? 0) /
                math.max(1, e.plan.calculation?.route.durationSeconds ?? 1))
            .clamp(1.0, 35.0);
    double meters = direct, seconds = direct / speed, cross = 0;
    if (path != null) {
      var lower = 0;
      for (var i = 0; i < next; i++) {
        if (e.actualStops[i].arrivedAt != null) lower = i;
      }
      final alternativeActive = _alternativePath != null;
      final projection = path.project(
        point,
        minimum: alternativeActive ? 0 : path.stops[lower],
        maximum: alternativeActive ? path.length : path.stops[next],
      );
      cross = next == 0 && !alternativeActive
          ? path.project(point).crossTrack
          : projection.crossTrack;
      if (next > 0 || alternativeActive) {
        meters = projection.crossTrack;
        seconds = 0;
        final legs = alternativeActive
            ? alternative!.legs
            : e.plan.calculation!.legs;
        final count = alternativeActive ? 1 : next;
        for (var i = 0; i < count; i++) {
          final start = path.stops[i], end = path.stops[i + 1];
          final fraction = end <= start
              ? 0.0
              : ((end - math.max(start, projection.along)) / (end - start))
                    .clamp(0.0, 1.0);
          meters += legs[i].distanceMeters * fraction;
          seconds += legs[i].durationSeconds * fraction;
        }
        final speed =
            (legs.fold<double>(0, (s, l) => s + l.distanceMeters) /
                    math.max(
                      1,
                      legs.fold<double>(0, (s, l) => s + l.durationSeconds),
                    ))
                .clamp(1.0, 35.0);
        seconds += projection.crossTrack / speed;
      }
    }
    if (fix.accuracy <= 35 && cross > math.max(75, fix.accuracy * 2)) {
      _offSince ??= _clock();
      if (sample) _offSamples++;
      if (_offSamples >= 2 &&
          _clock().difference(_offSince!) >= const Duration(seconds: 6)) {
        offRoute = true;
      }
    } else {
      _offSince = null;
      _offSamples = 0;
      offRoute = false;
    }
    _estimate = JourneyGpsEstimate(
      meters: meters,
      seconds: seconds,
      distanceToStop: direct,
      crossTrack: cross,
      near: fix.accuracy <= 25 && direct <= 50,
    );
  }

  Future<void> recalculate() async {
    if (!canRecalculate) return;
    if (_lastRouteAttempt != null &&
        _clock().difference(_lastRouteAttempt!) < const Duration(seconds: 12)) {
      routeError = 'Espera unos segundos antes de volver a recalcular.';
      _notify();
      return;
    }
    _lastRouteAttempt = _clock();
    final e = _execution!,
        next = e.nextStop!,
        generation = _generation,
        request = ++_request;
    recalculating = true;
    routeError = null;
    _notify();
    try {
      final route = await _routes.calculate([
        position!,
        e.plan.stops[next].point,
      ]);
      final path = await _prepare(
        JourneyGpsPathRequest(route.route.points, route.waypoints),
      );
      if (!_disposed &&
          generation == _generation &&
          request == _request &&
          _execution?.nextStop == next) {
        alternative = route;
        _alternativePath = path;
        offRoute = false;
        _offSamples = 0;
        _offSince = null;
        _updateEstimate();
      }
    } catch (error) {
      if (!_disposed && generation == _generation && request == _request) {
        routeError = error is StateError ? error.message.toString() : 'Sin conexión o ruta no disponible. Se conserva el trazado anterior.';
      }
    } finally {
      if (!_disposed && request == _request) {
        recalculating = false;
        _notify();
      }
    }
  }

  void explore() {
    if (followCamera) {
      followCamera = false;
      _notify();
    }
  }

  void follow() {
    followCamera = true;
    _notify();
  }

  void pause() {
    _wanted = false;
    _stop(clear: true);
    message = 'Seguimiento GPS pausado.';
    _notify();
  }

  void _clearAlternative() {
    _request++;
    recalculating = false;
    alternative = null;
    _alternativePath = null;
    routeError = null;
    offRoute = false;
    _offSince = null;
    _offSamples = 0;
  }

  void _stop({required bool clear}) {
    _generation++;
    _starting = false;
    _request++;
    recalculating = false;
    _cancelPositions();
    final services = _services;
    _services = null;
    if (services != null) {
      _cleanup = Future.wait([_cleanup, services.cancel()])
          .then((_) {})
          .catchError((Object _) {});
    }
    _watchdog?.cancel();
    _watchdog = null;
    if (clear) {
      _fix = null;
      _lastSignal = null;
      _lastAccepted = null;
      _estimate = null;
      offRoute = false;
      _offSince = null;
      _offSamples = 0;
    }
  }

  void _cancelPositions() {
    _watchdog?.cancel();
    _watchdog = null;
    _streamEpoch++;
    final positions = _positions;
    _positions = null;
    if (positions != null) {
      _cleanup = Future.wait([_cleanup, positions.cancel()])
          .then((_) {})
          .catchError((Object _) {});
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pathGeneration++;
    _features.removeListener(_preferenceChanged);
    _stop(clear: true);
    super.dispose();
  }
}
