import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/hourly_forecast.dart';

class HourlyForecastResult {
  HourlyForecastResult(this.forecasts, {this.error});
  final Map<String, HourlyForecast> forecasts;
  final String? error;
}

/// Caché volátil y acotada; no persiste coordenadas ni datos meteorológicos.
class OpenMeteoHourlyRepository {
  OpenMeteoHourlyRepository({
    http.Client? client,
    DateTime Function()? clock,
    // Pruebas universitarias no comerciales; revisar antes de uso comercial.
    // https://open-meteo.com/en/terms
    this.enabled = const bool.fromEnvironment(
      'AGRO_ROUTE_WEATHER_NONCOMMERCIAL',
      defaultValue: true,
    ),
  }) : _client = client ?? http.Client(),
       _clock = clock ?? DateTime.now;
  static final shared = OpenMeteoHourlyRepository();
  final http.Client _client;
  final DateTime Function() _clock;
  final bool enabled;
  final _cache = <String, HourlyForecast>{};
  final _attempts = <String, DateTime>{};
  Future<String?>? _pending;
  DateTime? _blockedUntil;
  static String key(LatLng p) =>
      '${p.latitude.toStringAsFixed(3)},${p.longitude.toStringAsFixed(3)}';
  static DateTime retryAt(String? header, DateTime now) {
    final seconds = int.tryParse(header ?? '');
    if (seconds != null) {
      return now.add(Duration(seconds: seconds < 60 ? 60 : seconds));
    }
    final match = RegExp(
      r'^\w{3}, (\d{2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$',
    ).firstMatch(header ?? '');
    final month = match == null
        ? -1
        : const [
            'Jan',
            'Feb',
            'Mar',
            'Apr',
            'May',
            'Jun',
            'Jul',
            'Aug',
            'Sep',
            'Oct',
            'Nov',
            'Dec',
          ].indexOf(match[2]!);
    if (match != null && month >= 0) {
      final date = DateTime.utc(
        int.parse(match[3]!),
        month + 1,
        int.parse(match[1]!),
        int.parse(match[4]!),
        int.parse(match[5]!),
        int.parse(match[6]!),
      );
      if (date.isAfter(now)) return date;
    }
    return now.add(const Duration(minutes: 5));
  }

  Map<String, HourlyForecast> _available(Iterable<String> keys) => {
    for (final key in keys)
      if (_cache[key] != null &&
          _clock().toUtc().difference(_cache[key]!.fetchedAt) <=
              const Duration(hours: 6))
        key: _cache[key]!,
  };
  Future<HourlyForecastResult> fetch(
    List<LatLng> points, {
    bool refresh = false,
  }) async {
    if (!enabled) {
      return HourlyForecastResult(
        {},
        error: 'Pronóstico por destino pendiente de habilitación.',
      );
    }
    if (points.length > 12 ||
        points.any(
          (p) =>
              !p.latitude.isFinite ||
              !p.longitude.isFinite ||
              p.latitude < -90 ||
              p.latitude > 90 ||
              p.longitude < -180 ||
              p.longitude > 180,
        )) {
      throw const FormatException('Selecciona hasta 12 ubicaciones válidas.');
    }
    final keys = points.map(key).toSet().toList();
    if (keys.isEmpty) return HourlyForecastResult({});
    while (_pending != null) {
      await _pending;
    }
    final now = _clock().toUtc();
    final missing = keys
        .where((k) => refresh || _cache[k] == null || _cache[k]!.stale(now))
        .toList();
    if (missing.isEmpty) return HourlyForecastResult(_available(keys));
    if (_blockedUntil?.isAfter(now) == true) {
      return HourlyForecastResult(
        _available(keys),
        error: 'Open-Meteo limitó las consultas. Intenta más tarde.',
      );
    }
    final ready = missing
        .where(
          (k) =>
              _attempts[k] == null ||
              now.difference(_attempts[k]!) >= const Duration(minutes: 1),
        )
        .toList();
    if (ready.isEmpty) {
      return HourlyForecastResult(
        _available(keys),
        error: missing.every((k) => _cache[k] != null && !_cache[k]!.stale(now))
            ? null
            : 'Espera un minuto antes de volver a consultar.',
      );
    }
    _pending = _request(ready).whenComplete(() => _pending = null);
    final error = await _pending;
    return HourlyForecastResult(_available(keys), error: error);
  }

  Future<String?> _request(List<String> keys) async {
    final now = _clock().toUtc();
    for (final k in keys) {
      _attempts.remove(k);
      _attempts[k] = now;
      while (_attempts.length > 64) {
        _attempts.remove(_attempts.keys.first);
      }
    }
    try {
      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': keys.map((k) => k.split(',')[0]).join(','),
        'longitude': keys.map((k) => k.split(',')[1]).join(','),
        'hourly': 'temperature_2m,weather_code,precipitation_probability,wind_speed_10m',
        'forecast_days': '16',
        'timezone': 'America/Guayaquil',
        'timeformat': 'unixtime',
        'temperature_unit': 'celsius',
        'wind_speed_unit': 'kmh',
      });
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode == 429) {
        _blockedUntil = retryAt(response.headers['retry-after'], now);
        return 'Open-Meteo limitó las consultas. Intenta más tarde.';
      }
      if (response.statusCode != 200) {
        return 'El servicio meteorológico no está disponible. Puedes continuar tu recorrido.';
      }
      if (response.bodyBytes.length > 4000000) {
        throw const FormatException('Respuesta demasiado grande.');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final locations = decoded is List ? decoded : [decoded];
      if (locations.length != keys.length) {
        throw const FormatException('Faltan destinos.');
      }
      var incomplete = false;
      for (var i = 0; i < keys.length; i++) {
        try {
          final forecast = HourlyForecast.fromMap(
            Map<String, dynamic>.from(locations[i] as Map),
            _clock().toUtc(),
          );
          _cache.remove(keys[i]);
          _cache[keys[i]] = forecast;
          while (_cache.length > 32) {
            _cache.remove(_cache.keys.first);
          }
        } on Object {
          incomplete = true;
        }
      }
      return incomplete
          ? 'Algunas paradas no tienen datos meteorológicos disponibles.'
          : null;
    } on TimeoutException {
      return 'El pronóstico tardó demasiado. Reintenta cuando tengas conexión.';
    } on Object {
      return 'No se pudo actualizar el pronóstico. Comprueba tu conexión e intenta de nuevo.';
    }
  }

  void close() => _client.close();
}
