import 'package:flutter/foundation.dart';

import '../../data/models/journey_schedule.dart';
import '../../data/models/producer_journey.dart';
import '../../../weather/data/models/hourly_forecast.dart';
import '../../../weather/data/repositories/open_meteo_hourly_repository.dart';

enum JourneyWeatherStatus {
  ready,
  missingTime,
  outsideHorizon,
  past,
  unavailable,
}

class JourneyStopWeather {
  JourneyStopWeather(
    this.stop,
    this.arrival,
    this.status, {
    this.forecast,
    this.weather,
  });
  final JourneyStop stop;
  final DateTime? arrival;
  final JourneyWeatherStatus status;
  final HourlyForecast? forecast;
  final HourlyWeather? weather;
}

class JourneyWeatherViewModel extends ChangeNotifier {
  JourneyWeatherViewModel(this.repository, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final OpenMeteoHourlyRepository repository;
  final DateTime Function() _clock;
  Map<String, HourlyForecast> _forecasts = {};
  List<JourneyStop> _stops = [];
  List<DateTime?> _arrivals = [];
  String? _pointSignature;
  DateTime? _lastAttempt;
  int _revision = 0;
  bool _disposed = false;
  bool loading = false;
  String? error;
  DateTime get now => _clock().toUtc();
  final rows = <JourneyStopWeather>[];

  JourneyWeatherStatus _status(DateTime? arrival) {
    if (arrival == null) return JourneyWeatherStatus.missingTime;
    final hour = DateTime.fromMillisecondsSinceEpoch(
      now.millisecondsSinceEpoch ~/ 3600000 * 3600000,
      isUtc: true,
    );
    if (arrival.isBefore(hour)) return JourneyWeatherStatus.past;
    final day = EcuadorClock.wall(now);
    final end = EcuadorClock.instant(day, 0, 0).add(const Duration(days: 16));
    return arrival.isBefore(end)
        ? JourneyWeatherStatus.ready
        : JourneyWeatherStatus.outsideHorizon;
  }

  void _render() {
    if (_disposed) return;
    rows.clear();
    for (var i = 0; i < _stops.length; i++) {
      final arrival = i < _arrivals.length ? _arrivals[i] : null;
      var status = _status(arrival);
      final cached = _forecasts[OpenMeteoHourlyRepository.key(_stops[i].point)];
      final forecast =
          cached != null &&
              now.difference(cached.fetchedAt) <= const Duration(hours: 6)
          ? cached
          : null;
      final weather = status == JourneyWeatherStatus.ready
          ? forecast?.at(arrival!)
          : null;
      if (status == JourneyWeatherStatus.ready && weather == null) {
        status = JourneyWeatherStatus.unavailable;
      }
      rows.add(
        JourneyStopWeather(
          _stops[i],
          arrival,
          status,
          forecast: forecast,
          weather: weather,
        ),
      );
    }
    notifyListeners();
  }

  Future<void> update(
    List<JourneyStop> stops,
    List<DateTime?> arrivals, {
    bool refresh = false,
  }) async {
    if (_disposed) return;
    _stops = List.of(stops);
    _arrivals = List.of(arrivals);
    final eligible = [
      for (var i = 0; i < stops.length; i++)
        if (_status(i < arrivals.length ? arrivals[i] : null) ==
            JourneyWeatherStatus.ready)
          stops[i].point,
    ];
    final signature =
        (eligible.map(OpenMeteoHourlyRepository.key).toSet().toList()..sort())
            .join(';');
    // Cambiar solo horarios o el orden reutiliza las series ya descargadas.
    final covered =
        eligible.isNotEmpty &&
        eligible.every((p) {
          final cached = _forecasts[OpenMeteoHourlyRepository.key(p)];
          return cached != null &&
              now.difference(cached.fetchedAt) <= const Duration(hours: 6);
        });
    final waiting =
        _pointSignature == signature &&
        (loading ||
            (_lastAttempt != null &&
                now.difference(_lastAttempt!) < const Duration(minutes: 1)));
    if (!refresh && (waiting || covered)) {
      if (_pointSignature != signature) {
        _pointSignature = signature;
        _revision++;
        loading = false;
        error = null;
      }
      _render();
      return;
    }
    _pointSignature = signature;
    final revision = ++_revision;
    error = null;
    if (eligible.isEmpty) {
      loading = false;
      _render();
      return;
    }
    loading = true;
    _lastAttempt = now;
    _render();
    try {
      final result = await repository.fetch(eligible, refresh: refresh);
      if (_disposed || revision != _revision) return;
      _forecasts = result.forecasts;
      error = result.error;
    } catch (_) {
      if (!_disposed && revision == _revision) error = 'No se pudo consultar el pronóstico. Puedes continuar el recorrido.';
    } finally {
      if (!_disposed && revision == _revision) {
        loading = false;
        _render();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    super.dispose();
  }
}
