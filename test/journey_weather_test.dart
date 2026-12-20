import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/features/weather/data/models/hourly_forecast.dart';
import 'package:proyecto_agro/features/weather/data/repositories/open_meteo_hourly_repository.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/producer_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/journey_schedule.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/journey_weather_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_weather_button.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_inline_weather.dart';

final initial = DateTime.utc(2026, 12, 12, 12, 20);
const point = LatLng(-1.6701, -78.6501), second = LatLng(-1.6801, -78.6601);
const stop = JourneyStop(name: 'Nombre privado no enviado', point: point);
Map<String, dynamic> forecastBody({int code = 61}) => {
  'hourly_units': {
    'time': 'unixtime',
    'temperature_2m': '°C',
    'weather_code': 'wmo code',
    'precipitation_probability': '%',
    'wind_speed_10m': 'km/h',
  },
  'hourly': <String, dynamic>{
    'time': List.generate(
      384,
      (i) =>
          DateTime.utc(
            2026,
            12,
            12,
            5,
          ).add(Duration(hours: i)).millisecondsSinceEpoch ~/
          1000,
    ),
    'temperature_2m': List.generate(384, (i) => 18 + i / 100),
    'weather_code': List.filled(384, code),
    'precipitation_probability': List.filled(384, 85),
    'wind_speed_10m': List.filled(384, 40),
  },
};
http.Response forecastResponse(http.Request request) {
  final count = request.url.queryParameters['latitude']!.split(',').length;
  return http.Response(
    jsonEncode(
      count == 1 ? forecastBody() : List.generate(count, (_) => forecastBody()),
    ),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

class FakeHourly extends OpenMeteoHourlyRepository {
  FakeHourly()
    : super(client: MockClient((_) async => http.Response('{}', 500)));
  final pending = <Completer<HourlyForecastResult>>[];
  @override
  Future<HourlyForecastResult> fetch(
    List<LatLng> points, {
    bool refresh = false,
  }) {
    final c = Completer<HourlyForecastResult>();
    pending.add(c);
    return c.future;
  }
}

void main() {
  test(
    'renueva al vencer una hora, conserva caché sin red y recupera conexión',
    () async {
      var now = initial, calls = 0;
      var offline = false;
      final repo = OpenMeteoHourlyRepository(
        clock: () => now,
        client: MockClient((r) async {
          calls++;
          return offline ? http.Response('{}', 503) : forecastResponse(r);
        }),
      );
      final model = JourneyWeatherViewModel(repo, clock: () => now);
      await model.update([stop], [now]);
      final original = model.rows.single.forecast;
      now = now.add(const Duration(hours: 1));
      offline = true;
      await model.update([stop], [now]);
      expect(calls, 2);
      expect(model.rows.single.weather, isNotNull);
      expect(model.rows.single.forecast, same(original));
      await model.update([stop], [now]);
      expect(calls, 2);
      now = now.add(const Duration(minutes: 1));
      offline = false;
      await model.update([stop], [now]);
      expect(calls, 3);
      expect(model.rows.single.forecast!.fetchedAt, now);
      model.dispose();
      repo.close();
    },
  );
  testWidgets(
    'clima integrado agrupa paradas y reutiliza caché al variar la llegada',
    (tester) async {
      final now = DateTime.fromMillisecondsSinceEpoch(
        DateTime.now().millisecondsSinceEpoch ~/ 3600000 * 3600000,
        isUtc: true,
      );
      var arrivals = [now, now.add(const Duration(hours: 1))];
      var calls = 0;
      final changes = ChangeNotifier();
      final repo = OpenMeteoHourlyRepository(
        client: MockClient((request) async {
          calls++;
          expect(
            request.url.queryParameters['latitude']!.split(','),
            hasLength(2),
          );
          final body = forecastBody();
          (body['hourly'] as Map<String, dynamic>)['time'] = List.generate(
            384,
            (i) =>
                now
                    .subtract(const Duration(hours: 1))
                    .add(Duration(hours: i))
                    .millisecondsSinceEpoch ~/
                1000,
          );
          return http.Response(
            jsonEncode([body, body]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: JourneyWeatherScope(
              repository: repo,
              readStops: () => [
                stop,
                const JourneyStop(name: 'Destino', point: second),
              ],
              readArrivals: () => arrivals,
              changes: changes,
              child: const Column(
                children: [
                  JourneyWeatherLine(index: 0),
                  JourneyWeatherLine(index: 1),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.textContaining('18 °C'), findsNWidgets(2));
      expect(find.textContaining('Lluvia 85%'), findsNWidgets(2));
      arrivals = [
        now.add(const Duration(hours: 2)),
        now.add(const Duration(hours: 3)),
      ];
      changes.notifyListeners();
      await tester.pumpAndSettle();
      expect(calls, 1);
      arrivals = [];
      changes.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.textContaining('°C'), findsNothing);
      expect(
        find.text('Clima disponible al definir la salida'),
        findsNWidgets(2),
      );
      expect(calls, 1);
      await tester.pumpWidget(const SizedBox());
      changes.dispose();
      repo.close();
    },
  );
  test('pronóstico académico habilitado por defecto, incluso en release', () {
    final repository = OpenMeteoHourlyRepository();
    expect(
      repository.enabled,
      const bool.fromEnvironment(
        'AGRO_ROUTE_WEATHER_NONCOMMERCIAL',
        defaultValue: true,
      ),
    );
  });
  test(
    'edad del pronóstico tolera desfase leve sin ocultar datos antiguos',
    () {
      final forecast = HourlyForecast(fetchedAt: initial, hours: {});
      expect(
        forecast.stale(initial.subtract(const Duration(seconds: 30))),
        isFalse,
      );
      expect(
        forecast.stale(initial.subtract(const Duration(minutes: 6))),
        isTrue,
      );
      expect(forecast.stale(initial.add(const Duration(hours: 1))), isTrue);
    },
  );
  test(
    'la misma parada recupera errores y renueva una serie caducada',
    () async {
      var now = initial, calls = 0;
      var fail = true;
      final repo = OpenMeteoHourlyRepository(
        clock: () => now,
        client: MockClient((r) async {
          calls++;
          return fail ? http.Response('{}', 503) : forecastResponse(r);
        }),
      );
      final model = JourneyWeatherViewModel(repo, clock: () => now);
      addTearDown(model.dispose);
      addTearDown(repo.close);
      await model.update([stop], [now]);
      expect(model.error, isNotNull);
      await model.update([stop], [now]);
      expect(calls, 1);
      now = now.add(const Duration(minutes: 1));
      fail = false;
      await model.update([stop], [now]);
      expect(calls, 2);
      expect(model.rows.single.status, JourneyWeatherStatus.ready);
      final fetched = model.rows.single.forecast!.fetchedAt;
      now = now.add(const Duration(hours: 7));
      await model.update([stop], [now]);
      expect(calls, 3);
      expect(model.rows.single.forecast!.fetchedAt, isNot(fetched));
    },
  );

  test(
    'tres lotes meteorológicos concurrentes serializan las descargas',
    () async {
      final gates = <Completer<void>>[];
      var active = 0, peak = 0;
      final repo = OpenMeteoHourlyRepository(
        clock: () => initial,
        client: MockClient((r) async {
          active++;
          if (active > peak) peak = active;
          final gate = Completer<void>();
          gates.add(gate);
          await gate.future;
          active--;
          return forecastResponse(r);
        }),
      );
      addTearDown(repo.close);
      final a = repo.fetch([point]);
      final b = repo.fetch([second]);
      final c = repo.fetch([const LatLng(-1.69, -78.67)]);
      await Future<void>.delayed(Duration.zero);
      expect(gates, hasLength(1));
      gates[0].complete();
      await Future<void>.delayed(Duration.zero);
      expect(gates, hasLength(2));
      gates[1].complete();
      await Future<void>.delayed(Duration.zero);
      expect(gates, hasLength(3));
      gates[2].complete();
      await Future.wait([a, b, c]);
      expect(peak, 1);
    },
  );
  testWidgets('Pendiente: tiempo límite no deja una carga infinita', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final repo = OpenMeteoHourlyRepository(
      clock: () => initial,
      client: MockClient((_) => pending.future),
    );
    final result = repo.fetch([point]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 13));
    expect((await result).error, contains('tardó demasiado'));
    pending.complete(http.Response('{}', 503));
    await tester.pump();
    repo.close();
  });
  test('Pendiente: guardado, programación y ejecución reutilizan la serie al cambiar horarios', () async {
    var now = initial, calls = 0;
    final repo = OpenMeteoHourlyRepository(
      clock: () => now,
      client: MockClient((r) async {
        calls++;
        return forecastResponse(r);
      }),
    );
    final plan = ProducerJourney.fromMap({
      'id_recorrido': 'recorrido',
      'titulo': 'Guardado',
      'estado': 'borrador',
      'salida_at': initial.toIso8601String(),
      'recorrido_paradas': [
        {
          'nombre': 'Origen',
          'latitud': point.latitude,
          'longitud': point.longitude,
          'orden': 0,
          'duracion_visita_minutos': 0,
        },
        {
          'nombre': 'Destino',
          'latitud': second.latitude,
          'longitud': second.longitude,
          'orden': 1,
          'duracion_visita_minutos': 15,
        },
      ],
      'geometria': {
        'type': 'LineString',
        'coordinates': [
          [point.longitude, point.latitude],
          [second.longitude, second.latitude],
        ],
        'waypoints': [
          [point.longitude, point.latitude],
          [second.longitude, second.latitude],
        ],
        'distanceMeters': 1000,
        'durationSeconds': 3600,
        'segments': [
          {'distanceMeters': 1000, 'durationSeconds': 3600},
        ],
      },
    });
    expect(plan.calculation, isNotNull);
    final model = JourneyWeatherViewModel(repo, clock: () => now);
    await model.update(
      plan.stops,
      plannedJourneyArrivals(plan.stops, plan.calculation, plan.departure),
    );
    expect(
      model.rows.last.arrival?.toUtc(),
      initial.add(const Duration(hours: 1)),
    );
    expect(calls, 1);
    final schedule = JourneySchedule(
      id: 'programación',
      journeyId: plan.id,
      kind: 'unico',
      start: initial,
      hour: 7,
      minute: 20,
      days: [],
      plan: plan,
      next: initial.add(const Duration(days: 1)),
    );
    await model.update(
      plan.stops,
      plannedJourneyArrivals(plan.stops, plan.calculation, schedule.next),
    );
    expect(
      model.rows.last.arrival?.toUtc(),
      initial.add(const Duration(days: 1, hours: 1)),
    );
    expect(calls, 1);
    now = initial.add(const Duration(hours: 3, minutes: 50));
    final execution = JourneyExecution(
      id: 'ejecución',
      departure: initial,
      end: now,
      state: 'en_curso',
      plan: plan,
      startedAt: initial.add(const Duration(hours: 3)),
      actualStops: [
        ExecutionStop(
          state: 'completada',
          arrivedAt: initial.add(const Duration(hours: 3)),
          departedAt: initial.add(const Duration(hours: 3, minutes: 45)),
        ),
        const ExecutionStop(state: 'pendiente'),
      ],
    );
    await model.update(plan.stops, execution.estimatedArrivals(now));
    expect(model.rows.first.status, JourneyWeatherStatus.past);
    expect(
      model.rows.last.arrival?.toUtc(),
      initial.add(const Duration(hours: 4, minutes: 45)),
    );
    expect(model.rows.last.weather, isNotNull);
    expect(model.rows.last.forecast!.fetchedAt, now);
    expect(model.rows.last.forecast!.stale(now), isFalse);
    expect(
      calls,
      2,
      reason: 'Los horarios reutilizan la serie; su caducidad sí requiere renovación.',
    );
    model.dispose();
    repo.close();
  });
  test('Agrupa, deduplica, redondea coordenadas y conserva solo parámetros meteorológicos', () async {
    var calls = 0;
    final repo = OpenMeteoHourlyRepository(
      clock: () => initial,
      client: MockClient((r) async {
        calls++;
        expect(r.url.queryParameters['latitude'], '-1.670,-1.680');
        expect(r.url.queryParameters['longitude'], '-78.650,-78.660');
        expect(r.url.queryParameters['forecast_days'], '16');
        expect(r.url.queryParameters['timeformat'], 'unixtime');
        expect(r.url.queryParameters['timezone'], 'America/Guayaquil');
        expect(r.url.queryParameters.keys.toSet(), {
          'latitude',
          'longitude',
          'hourly',
          'forecast_days',
          'timeformat',
          'timezone',
          'temperature_unit',
          'wind_speed_unit',
        });
        expect(
          r.headers.keys.any((h) => h.toLowerCase() == 'authorization'),
          isFalse,
        );
        return forecastResponse(r);
      }),
    );
    final result = await repo.fetch([point, second, point]);
    expect(result.forecasts.length, 2);
    expect(calls, 1);
    await repo.fetch([second, point]);
    expect(calls, 1);
    repo.close();
  });
  test('Solicitudes concurrentes comparten descarga y actualizar repetidamente usa caché', () async {
    var calls = 0;
    final gate = Completer<void>();
    final repo = OpenMeteoHourlyRepository(
      clock: () => initial,
      client: MockClient((r) async {
        calls++;
        await gate.future;
        return forecastResponse(r);
      }),
    );
    final a = repo.fetch([point]), b = repo.fetch([point]);
    gate.complete();
    await Future.wait([a, b]);
    expect(calls, 1);
    await repo.fetch([point], refresh: true);
    expect(calls, 1);
    repo.close();
  });
  test('Fallo de red conserva datos señalados como antiguos y los retira a las seis horas', () async {
    var now = initial;
    var fail = false;
    final repo = OpenMeteoHourlyRepository(
      clock: () => now,
      client: MockClient((r) async {
        if (fail) throw StateError('Sin internet');
        return forecastResponse(r);
      }),
    );
    await repo.fetch([point]);
    now = now.add(const Duration(minutes: 61));
    fail = true;
    final stale = await repo.fetch([point]);
    expect(stale.error, isNotNull);
    expect(stale.forecasts.values.single.stale(now), isTrue);
    now = now.add(const Duration(hours: 6));
    expect((await repo.fetch([point])).forecasts, isEmpty);
    repo.close();
  });
  test(
    '429 respeta Retry-After para todos los destinos, con número y fecha HTTP',
    () async {
      var now = initial, calls = 0;
      final repo = OpenMeteoHourlyRepository(
        clock: () => now,
        client: MockClient((r) async {
          calls++;
          return http.Response('{}', 429, headers: {'retry-after': '300'});
        }),
      );
      expect((await repo.fetch([point])).error, contains('limitó'));
      await repo.fetch([second]);
      expect(calls, 1);
      now = now.add(const Duration(minutes: 6));
      await repo.fetch([second]);
      expect(calls, 2);
      expect(
        OpenMeteoHourlyRepository.retryAt(
          'Sat, 12 Dec 2026 14:00:00 GMT',
          initial,
        ),
        DateTime.utc(2026, 12, 12, 14),
      );
      repo.close();
    },
  );
  test('Respuesta parcial conserva destinos válidos; valores ausentes no se convierten en cero', () async {
    final body = forecastBody();
    final h = body['hourly'] as Map<String, dynamic>;
    h['temperature_2m'] = List<dynamic>.from(h['temperature_2m']);
    h['precipitation_probability'] = List<dynamic>.from(
      h['precipitation_probability'],
    );
    h['temperature_2m'][7] = null;
    h['precipitation_probability'][7] = null;
    h['wind_speed_10m'][7] = -1;
    final parsed = HourlyForecast.fromMap(body, initial).at(initial)!;
    expect(parsed.temperature, isNull);
    expect(parsed.rainProbability, isNull);
    expect(parsed.windKmh, isNull);
    final repo = OpenMeteoHourlyRepository(
      clock: () => initial,
      client: MockClient(
        (_) async => http.Response(
          jsonEncode([
            forecastBody(),
            {'hourly': {}},
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    final response = await repo.fetch([point, second]);
    expect(response.forecasts.length, 1);
    expect(response.error, isNotNull);
    repo.close();
  });
  test(
    'Caché acotada a 32 destinos y validaciones antes de consultar',
    () async {
      var calls = 0, now = initial;
      final repo = OpenMeteoHourlyRepository(
        clock: () => now,
        client: MockClient((r) async {
          calls++;
          return forecastResponse(r);
        }),
      );
      final coords = List.generate(36, (i) => LatLng(-1 - i * .01, -78));
      for (var i = 0; i < 36; i += 12) {
        await repo.fetch(coords.sublist(i, i + 12));
      }
      expect(calls, 3);
      now = now.add(const Duration(minutes: 2));
      await repo.fetch([coords.first]);
      expect(calls, 4);
      await expectLater(
        repo.fetch(List.filled(13, point)),
        throwsFormatException,
      );
      repo.close();
    },
  );
  test('Selecciona hora UTC correcta, reutiliza series al cambiar ETA y conserva fecha de consulta', () async {
    var calls = 0;
    final repo = OpenMeteoHourlyRepository(
      clock: () => initial,
      client: MockClient((r) async {
        calls++;
        return forecastResponse(r);
      }),
    );
    final model = JourneyWeatherViewModel(repo, clock: () => initial);
    await model.update([stop], [initial]);
    final first = model.rows.single;
    expect(first.weather!.time, DateTime.utc(2026, 12, 12, 12));
    await model.update([stop], [initial.add(const Duration(hours: 2))]);
    expect(calls, 1);
    expect(model.rows.single.weather!.time, DateTime.utc(2026, 12, 12, 14));
    expect(model.rows.single.forecast!.fetchedAt, first.forecast!.fetchedAt);
    model.dispose();
    repo.close();
  });
  test(
    'Sin horario, fecha pasada y fuera del horizonte no consumen solicitudes',
    () async {
      var calls = 0;
      final repo = OpenMeteoHourlyRepository(
        clock: () => initial,
        client: MockClient((r) async {
          calls++;
          return forecastResponse(r);
        }),
      );
      final model = JourneyWeatherViewModel(repo, clock: () => initial);
      await model.update(
        [stop, stop, stop],
        [null, DateTime.utc(2026, 12, 12, 10), DateTime.utc(2026, 12, 28, 5)],
      );
      expect(model.rows.map((r) => r.status), [
        JourneyWeatherStatus.missingTime,
        JourneyWeatherStatus.past,
        JourneyWeatherStatus.outsideHorizon,
      ]);
      expect(calls, 0);
      model.dispose();
      repo.close();
    },
  );
  test(
    'Descarta respuestas antiguas y no notifica tras liberar el modelo',
    () async {
      final repo = FakeHourly();
      final model = JourneyWeatherViewModel(repo, clock: () => initial);
      final a = model.update([stop], [initial]);
      final b = model.update(
        [JourneyStop(name: 'Otra', point: second)],
        [initial],
      );
      repo.pending[1].complete(
        HourlyForecastResult({
          OpenMeteoHourlyRepository.key(second): HourlyForecast.fromMap(
            forecastBody(code: 95),
            initial,
          ),
        }),
      );
      await b;
      repo.pending[0].complete(
        HourlyForecastResult({
          OpenMeteoHourlyRepository.key(point): HourlyForecast.fromMap(
            forecastBody(),
            initial,
          ),
        }),
      );
      await a;
      expect(model.rows.single.stop.name, 'Otra');
      expect(model.rows.single.weather!.storm, isTrue);
      final c = model.update([stop], [initial]);
      model.dispose();
      repo.pending[2].complete(HourlyForecastResult({}));
      await c;
      repo.close();
    },
  );
  test('Activación de producción pendiente no consulta el proveedor', () async {
    var calls = 0;
    final repo = OpenMeteoHourlyRepository(
      enabled: false,
      client: MockClient((r) async {
        calls++;
        return forecastResponse(r);
      }),
    );
    expect((await repo.fetch([point])).error, contains('habilitación'));
    expect(calls, 0);
    repo.close();
  });
  testWidgets(
    'Muestra métricas, recomendaciones, atribución y actualización sin reconstruir mapas',
    (tester) async {
      var calls = 0;
      final repo = OpenMeteoHourlyRepository(
        clock: () => initial,
        client: MockClient((r) async {
          calls++;
          return forecastResponse(r);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyWeatherView(
            readStops: () => [stop],
            readArrivals: () => [initial],
            clock: () => initial,
            repository: repo,
            live: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Lluvia: 85%'), findsOneWidget);
      expect(find.textContaining('Viento: 40.0 km/h'), findsOneWidget);
      expect(
        find.textContaining('Protege la carga de la lluvia'),
        findsNothing,
      );
      await tester.ensureVisible(find.text('Recomendaciones y detalles'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recomendaciones y detalles'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Protege la carga de la lluvia'),
        findsOneWidget,
      );
      expect(find.textContaining('Consultado:'), findsOneWidget);
      expect(find.text('Datos de Open-Meteo'), findsOneWidget);
      expect(find.text('CC BY 4.0'), findsOneWidget);
      await tester.pump(const Duration(minutes: 2));
      expect(calls, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      repo.close();
    },
  );
}
