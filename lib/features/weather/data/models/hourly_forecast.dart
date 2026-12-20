class HourlyWeather {
  const HourlyWeather({
    required this.time,
    this.temperature,
    this.code,
    this.rainProbability,
    this.windKmh,
  });
  final DateTime time;
  final double? temperature, rainProbability, windKmh;
  final int? code;
  bool get storm => code == 95 || code == 96 || code == 99;
  bool get wet =>
      const [51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82].contains(code);
  List<String> get recommendations => [
    if (storm) 'Evita cargar o descargar a la intemperie durante tormentas.',
    if (wet || (rainProbability ?? 0) >= 60) 'Protege la carga de la lluvia con una cubierta y conserva la ventilación.',
    if ((windKmh ?? 0) >= 35) 'Asegura cajas y cubiertas frente al viento.',
    if (temperature != null && temperature! >= 30)
      'Mantén los productos a la sombra y reduce su exposición al calor.',
    if (temperature != null && temperature! <= 3) 'Protege del frío los productos sensibles según sus condiciones de conservación.',
  ];
}

class HourlyForecast {
  HourlyForecast({
    required this.fetchedAt,
    required Map<int, HourlyWeather> hours,
  }) : hours = Map.unmodifiable(hours);
  final DateTime fetchedAt;
  final Map<int, HourlyWeather> hours;
  bool stale(DateTime now) =>
      now.difference(fetchedAt) >= const Duration(hours: 1) ||
      // El reloj de la ejecución proviene del servidor; admite desfase leve.
      fetchedAt.difference(now) > const Duration(minutes: 5);
  HourlyWeather? at(DateTime arrival) =>
      hours[arrival.toUtc().millisecondsSinceEpoch ~/ 3600000];

  factory HourlyForecast.fromMap(
    Map<String, dynamic> data,
    DateTime fetchedAt,
  ) {
    final hourly = data['hourly'], units = data['hourly_units'];
    if (hourly is! Map ||
        units is! Map ||
        units['temperature_2m'] != '°C' ||
        units['wind_speed_10m'] != 'km/h' ||
        units['precipitation_probability'] != '%' ||
        units['time'] != 'unixtime') {
      throw const FormatException('Unidades o datos horarios no disponibles.');
    }
    const fields = [
      'time',
      'temperature_2m',
      'weather_code',
      'precipitation_probability',
      'wind_speed_10m',
    ];
    final times = hourly['time'];
    if (times is! List ||
        times.isEmpty ||
        times.length > 384 ||
        fields.any(
          (f) =>
              hourly[f] is! List || (hourly[f] as List).length != times.length,
        )) {
      throw const FormatException('Pronóstico horario incompleto.');
    }
    double? number(Object? v, double min, double max) =>
        v is num && v.isFinite && v >= min && v <= max ? v.toDouble() : null;
    final hours = <int, HourlyWeather>{};
    int? previous;
    for (var i = 0; i < times.length; i++) {
      final value = times[i];
      if (value is! int ||
          (previous != null && value - previous != 3600) ||
          value % 3600 != 0) {
        throw const FormatException('Horas del pronóstico inválidas.');
      }
      previous = value;
      final code = number(hourly['weather_code'][i], 0, 99);
      hours[value ~/ 3600] = HourlyWeather(
        time: DateTime.fromMillisecondsSinceEpoch(value * 1000, isUtc: true),
        temperature: number(hourly['temperature_2m'][i], -100, 80),
        code: code != null && code == code.roundToDouble()
            ? code.toInt()
            : null,
        rainProbability: number(hourly['precipitation_probability'][i], 0, 100),
        windKmh: number(hourly['wind_speed_10m'][i], 0, 500),
      );
    }
    return HourlyForecast(fetchedAt: fetchedAt.toUtc(), hours: hours);
  }
}
