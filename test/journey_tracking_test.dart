import 'map_panel_test_helpers.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/behavior/device_features.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/journey_calculation.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/journey_gps_path.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/journey_schedule.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_location_source.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_route_repository.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_schedule_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/journey_execution_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/journey_tracking_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/journey_foreground_session.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_sharing_repository.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/shared_journey.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/journey_execution_view.dart';

import 'journey_execution_test.dart' show fixture, startTime;

class _PrivateSharing extends JourneySharingRepository {
  @override
  Future<JourneyShareAuthorization?> authorization(String execution) async =>
      null;
}

class _Gps extends JourneyLocationSource {
  final points = StreamController<Position>.broadcast(sync: true);
  final service = StreamController<bool>.broadcast(sync: true);
  JourneyGpsAccess allowed = JourneyGpsAccess.allowed;
  Completer<JourneyGpsAccess>? pending;
  final requests = <bool>[];
  @override
  Future<JourneyGpsAccess> access({bool request = false}) async {
    requests.add(request);
    return pending?.future ?? allowed;
  }

  @override
  Stream<Position> positions() => points.stream;
  @override
  Stream<bool> services() => service.stream;
  Future<void> close() async {
    await points.close();
    await service.close();
  }
}

class _Routes extends JourneyRouteRepository {
  int calls = 0;
  bool fail = false;
  List<LatLng>? last;
  Completer<JourneyCalculation>? pending;
  JourneyCalculation answer() => JourneyCalculation.fromMap({
    'points': [
      for (final p in last!) {'latitude': p.latitude, 'longitude': p.longitude},
    ],
    'distanceMeters': 1000,
    'durationSeconds': 600,
    'segments': [
      {'distanceMeters': 1000, 'durationSeconds': 600},
    ],
  }, last!);
  @override
  Future<JourneyCalculation> calculate(List<LatLng> points) async {
    calls++;
    last = points;
    if (fail) throw StateError('Sin conexión. Reintenta.');
    return pending?.future ?? answer();
  }
}

class _Executions extends JourneyScheduleRepository {
  Map<String, dynamic> row = fixture();
  int reads = 0;
  Completer<ExecutionReading>? reading;
  Completer<ExecutionReading>? pending;
  @override
  Future<ExecutionReading> execution({String? id}) async {
    reads++;
    return reading?.future ??
        ExecutionReading(JourneyExecution.fromMap(row), startTime);
  }

  @override
  Future<ExecutionReading> operateExecution(
    Map<String, dynamic> params,
  ) async => pending!.future;
}

JourneyExecution moving() => JourneyExecution.fromMap(
  fixture(
    actual: [
      {
        'estado': 'completada',
        'llegada_real_at': startTime.toIso8601String(),
        'salida_real_at': startTime.toIso8601String(),
        'permanencia_segundos': 0,
      },
      {'estado': 'pendiente'},
      {'estado': 'pendiente'},
    ],
  ),
);
Position fix(
  DateTime time, {
  double latitude = -1.675,
  double longitude = -78.65,
  double accuracy = 10,
}) => Position(
  latitude: latitude,
  longitude: longitude,
  timestamp: time,
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);
Future<void> flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('la sesión comparte lecturas y descarta respuestas tras logout', (
    tester,
  ) async {
    final source = _Gps();
    final repo = _Executions()..reading = Completer<ExecutionReading>();
    final gps = JourneyTrackingViewModel(
      source: source,
      features: DeviceFeatures(),
      clock: () => startTime,
      prepare: (r) async => prepareJourneyGpsPath(r),
    );
    final session = JourneyForegroundSession(
      tracking: gps,
      repository: repo,
      sharingRepository: _PrivateSharing(),
    );
    session.setAccount('productor');
    final a = session.refresh(), b = session.refresh();
    expect(identical(a, b), isTrue);
    expect(repo.reads, 1);
    session.setAccount(null);
    repo.reading!.complete(
      ExecutionReading(JourneyExecution.fromMap(fixture()), startTime),
    );
    await Future.wait([a, b]);
    await tester.runAsync(flush);
    expect(source.points.hasListener, isFalse);
    await session.refresh();
    expect(repo.reads, 1);
    session.dispose();
    await source.close();
  });
  testWidgets(
    'cerrar la vista de ejecución conserva el GPS de la sesión autorizada',
    (tester) async {
      final source = _Gps(), repo = _Executions();
      final model = JourneyExecutionViewModel(repo);
      await model.load();
      final gps = JourneyTrackingViewModel(
        source: source,
        features: DeviceFeatures(),
        clock: () => startTime,
        prepare: (r) async => prepareJourneyGpsPath(r),
      );
      final session = JourneyForegroundSession(
        tracking: gps,
        repository: repo,
        sharingRepository: _PrivateSharing(),
      );
      session.setAccount('productor');
      await tester.runAsync(flush);
      await tester.pumpWidget(
        Provider<JourneyForegroundSession>.value(
          value: session,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          JourneyExecutionView(model: model, showTiles: false),
                    ),
                  ),
                  child: const Text('Ejecución'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ejecución'));
      await tester.pumpAndSettle();
      expect(source.points.hasListener, isTrue);
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      expect(source.points.hasListener, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      session.dispose();
      model.dispose();
      await source.close();
    },
  );
  testWidgets(
    'sesión conserva GPS entre pantallas y lo detiene en segundo plano, cierre y finalización',
    (tester) async {
      final source = _Gps(), repo = _Executions();
      final gps = JourneyTrackingViewModel(
        source: source,
        features: DeviceFeatures(),
        clock: () => startTime,
        prepare: (r) async => prepareJourneyGpsPath(r),
      );
      final session = JourneyForegroundSession(
        tracking: gps,
        repository: repo,
        sharingRepository: _PrivateSharing(),
      );
      session.setAccount('productor');
      await tester.runAsync(flush);
      expect(source.points.hasListener, isTrue);
      // Consultar otra ejecución histórica no sustituye la que sigue activa.
      session.update(
        JourneyExecution.fromMap({
          ...fixture(state: 'finalizado'),
          'id_ejecucion': 'historial',
        }),
        owner: 'productor',
      );
      await tester.runAsync(flush);
      expect(source.points.hasListener, isTrue);
      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.runAsync(flush);
      expect(source.points.hasListener, isFalse);
      session.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.runAsync(flush);
      expect(source.points.hasListener, isTrue);
      session.update(
        JourneyExecution.fromMap(fixture(state: 'finalizado')),
        owner: 'productor',
      );
      await tester.runAsync(flush);
      expect(source.points.hasListener, isFalse);
      session.update(JourneyExecution.fromMap(fixture()), owner: 'productor');
      await tester.runAsync(flush);
      expect(source.points.hasListener, isTrue);
      session.setAccount(null);
      await tester.runAsync(flush);
      expect(source.points.hasListener, isFalse);
      // Un callback de la pantalla anterior no reactiva el GPS después del logout.
      session.update(JourneyExecution.fromMap(fixture()), owner: 'productor');
      await tester.runAsync(flush);
      expect(source.points.hasListener, isFalse);
      session.dispose();
      await source.close();
    },
  );

  test(
    'consentimiento desactivado no consulta permisos ni inicia GPS',
    () async {
      final features = DeviceFeatures();
      await features.setEnabled(DeviceFeature.location, false);
      expect(
        await JourneyLocationSource(features: features).access(request: true),
        JourneyGpsAccess.disabledInApp,
      );
      features.dispose();
    },
  );
  testWidgets(
    'respeta movimiento reducido y conserva GPS al ocultar una pantalla interna',
    (tester) async {
      final source = _Gps(), repo = _Executions();
      final execution = JourneyExecutionViewModel(repo);
      await execution.load();
      final visible = ValueNotifier(true);
      final gps = JourneyTrackingViewModel(
        source: source,
        features: DeviceFeatures(),
        clock: () => startTime,
        prepare: (r) async => prepareJourneyGpsPath(r),
      );
      addTearDown(execution.dispose);
      addTearDown(visible.dispose);
      addTearDown(source.close);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (_, value, child) =>
                TickerMode(enabled: value, child: child!),
            child: JourneyExecutionView(
              model: execution,
              tracking: gps,
              showTiles: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      source.points.add(fix(startTime));
      await tester.pump();
      expect(find.byKey(const Key('journey-current-position')), findsOneWidget);
      await revealPanel(tester, find.text('Llegué'));
      expect(find.widgetWithText(FilledButton, 'Llegué'), findsOneWidget);
      expect(find.textContaining('restantes'), findsOneWidget);
      expect(find.textContaining('Llegada estimada:'), findsOneWidget);
      await tester.tap(find.byTooltip('Opciones del recorrido activo'));
      await tester.pumpAndSettle();
      expect(find.text('Pausar GPS'), findsOneWidget);
      expect(find.text('Clima por parada'), findsOneWidget);
      expect(find.text('Compartir visitas comerciales'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.dragFrom(
        tester.getTopLeft(find.byType(FlutterMap)) + const Offset(150, 100),
        const Offset(80, 20),
      );
      await tester.pumpAndSettle();
      expect(gps.followCamera, isFalse);
      await tester.tap(find.byTooltip('Volver a mi ubicación'));
      await tester.pump();
      expect(gps.followCamera, isTrue);
      visible.value = false;
      await tester.pump();
      await tester.runAsync(flush);
      expect(source.points.hasListener, isTrue);
      visible.value = true;
      await tester.pump();
      await tester.runAsync(flush);
      await tester.pump();
      expect(source.points.hasListener, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test('proyección usa carretera guardada, conserva orden y admite puntos repetidos', () {
    final path = JourneyGpsPath.prepare(
      [const LatLng(0, 0), const LatLng(0, .01), const LatLng(.01, .01)],
      [const LatLng(0, 0), const LatLng(0, .01), const LatLng(.01, .01)],
    );
    final p = path.project(const LatLng(0, .005), maximum: path.stops[1]);
    expect(p.crossTrack, closeTo(0, .1));
    expect(p.along, path.length * .25);
    expect(path.stops, [0, path.length / 2, path.length]);
    final repeated = JourneyGpsPath.prepare(
      [const LatLng(0, 0), const LatLng(0, 0), const LatLng(0, .01)],
      [const LatLng(0, 0), const LatLng(0, .01)],
    );
    expect(repeated.project(const LatLng(0, .005)).along, isPositive);
  });
  test('filtra movimiento/tiempo, calcula próximo tramo y no consulta ORS ni confirma visitas', () async {
    final source = _Gps(), routes = _Routes();
    var now = startTime;
    final gps = JourneyTrackingViewModel(
      source: source,
      routes: routes,
      features: DeviceFeatures(),
      clock: () => now,
      prepare: (r) async => prepareJourneyGpsPath(r),
    );
    addTearDown(() async {
      gps.dispose();
      await source.close();
    });
    final execution = moving();
    await gps.configure(execution, foreground: true);
    source.points.add(fix(now));
    expect(gps.estimate!.meters, closeTo(500, 2));
    expect(gps.estimate!.seconds, closeTo(300, 2));
    var notices = 0;
    gps.addListener(() => notices++);
    now = now.add(const Duration(seconds: 3));
    source.points.add(fix(now, latitude: -1.675001));
    expect(notices, 0);
    now = now.add(const Duration(seconds: 5));
    source.points.add(fix(now, latitude: -1.675001));
    expect(notices, 1);
    now = now.add(const Duration(seconds: 3));
    source.points.add(fix(now, latitude: -1.6798));
    expect(gps.estimate!.near, isTrue);
    expect(execution.actualStops[1].state, 'pendiente');
    expect(routes.calls, 0);
    gps.explore();
    expect(gps.followCamera, isFalse);
    gps.follow();
    expect(gps.followCamera, isTrue);
  });
  test('descarta señal imprecisa/antigua y pausa estimaciones cuando no hay fixes recientes', () async {
    final source = _Gps();
    var now = startTime;
    final gps = JourneyTrackingViewModel(
      source: source,
      features: DeviceFeatures(),
      clock: () => now,
      prepare: (r) async => prepareJourneyGpsPath(r),
    );
    addTearDown(() async {
      gps.dispose();
      await source.close();
    });
    await gps.configure(moving(), foreground: true);
    source.points.add(fix(now.subtract(const Duration(minutes: 2))));
    expect(gps.position, isNull);
    source.points.add(fix(now));
    final point = gps.position;
    now = now.add(const Duration(seconds: 3));
    source.points.add(fix(now, accuracy: 150, latitude: -1.68));
    expect(gps.position, point);
    expect(gps.estimate, isNull);
    source.points.add(fix(now));
    expect(gps.estimate, isNotNull);
    now = now.add(const Duration(seconds: 36));
    gps.checkFreshness();
    expect(gps.fresh, isFalse);
    expect(gps.estimate, isNull);
    source.points.add(fix(now));
    expect(gps.fresh, isTrue);
  });
  test('detecta desvío sostenido y recalcula solo por acción explícita, sin tocar el plan', () async {
    final source = _Gps(), routes = _Routes();
    var now = startTime;
    final gps = JourneyTrackingViewModel(
      source: source,
      routes: routes,
      features: DeviceFeatures(),
      clock: () => now,
      prepare: (r) async => prepareJourneyGpsPath(r),
    );
    addTearDown(() async {
      gps.dispose();
      await source.close();
    });
    final execution = moving();
    await gps.configure(execution, foreground: true);
    source.points.add(fix(now, longitude: -78.647));
    expect(gps.offRoute, isFalse);
    now = now.add(const Duration(seconds: 8));
    await gps.configure(execution, foreground: true);
    expect(
      gps.offRoute,
      isFalse,
      reason: 'No cuenta dos veces la misma lectura',
    );
    source.points.add(fix(now, longitude: -78.647));
    expect(gps.offRoute, isTrue);
    expect(routes.calls, 0);
    routes.pending = Completer<JourneyCalculation>();
    final savedPoints = execution.plan.stops.map((stop) => stop.point).toList();
    final result = gps.recalculate();
    await gps.recalculate();
    expect(routes.calls, 1);
    expect(routes.last!.length, 2);
    expect(
      routes.last!.first,
      gps.position,
      reason: 'El acceso temporal parte del GPS, no del origen guardado',
    );
    expect(routes.last!.last, execution.plan.stops[1].point);
    routes.pending!.complete(routes.answer());
    await result;
    expect(gps.alternative, isNotNull);
    expect(
      execution.plan.stops.map((stop) => stop.point).toList(),
      savedPoints,
      reason: 'El GPS y el recálculo no desplazan las paradas guardadas',
    );
    expect(execution.plan.calculation!.route.distanceMeters, 2000);
    expect(execution.resolved, 1);
    expect(gps.offRoute, isFalse);
    // Cambiar la próxima parada descarta el acceso temporal.
    final changed = fixture(
      actual: [
        {'estado': 'completada'},
        {'estado': 'omitida'},
        {'estado': 'pendiente'},
      ],
    );
    await gps.configure(JourneyExecution.fromMap(changed), foreground: true);
    expect(gps.alternative, isNull);
  });
  test(
    'fallo de internet conserva plan y GPS; no reintenta ORS automáticamente',
    () async {
      final source = _Gps(), routes = _Routes()..fail = true;
      var now = startTime;
      final gps = JourneyTrackingViewModel(
        source: source,
        routes: routes,
        features: DeviceFeatures(),
        clock: () => now,
        prepare: (r) async => prepareJourneyGpsPath(r),
      );
      addTearDown(() async {
        gps.dispose();
        await source.close();
      });
      await gps.configure(moving(), foreground: true);
      source.points.add(fix(now, longitude: -78.647));
      now = now.add(const Duration(seconds: 8));
      source.points.add(fix(now, longitude: -78.647));
      await gps.recalculate();
      expect(gps.routeError, contains('Sin conexión'));
      expect(gps.alternative, isNull);
      expect(gps.running, isTrue);
      await gps.recalculate();
      expect(
        routes.calls,
        1,
        reason: 'Un fallo no permite repetir ORS inmediatamente',
      );
      expect(gps.routeError, contains('Espera unos segundos'));
      now = now.add(const Duration(seconds: 8));
      source.points.add(fix(now, longitude: -78.647));
      expect(routes.calls, 1);
      now = now.add(const Duration(seconds: 4));
      source.points.add(fix(now, longitude: -78.647));
      await gps.recalculate();
      expect(
        routes.calls,
        2,
        reason: 'Tras la espera se permite reintentar explícitamente',
      );
    },
  );
  test('no inicia con permiso denegado y solo solicita permiso mediante acción explícita', () async {
    final source = _Gps()..allowed = JourneyGpsAccess.denied;
    final gps = JourneyTrackingViewModel(
      source: source,
      features: DeviceFeatures(),
      prepare: (r) async => prepareJourneyGpsPath(r),
    );
    addTearDown(() async {
      gps.dispose();
      await source.close();
    });
    await gps.configure(moving(), foreground: true);
    expect(source.requests, [false]);
    expect(source.points.hasListener, isFalse);
    expect(gps.permissionRequired, isTrue);
    source.allowed = JourneyGpsAccess.allowed;
    await gps.retry(requestPermission: true);
    expect(source.requests, [false, true]);
    expect(source.points.hasListener, isTrue);
  });
  test(
    'respeta Seguridad y cancela suscripciones al pausar, salir o terminar',
    () async {
      final source = _Gps(), features = DeviceFeatures();
      var now = startTime;
      final gps = JourneyTrackingViewModel(
        source: source,
        features: features,
        clock: () => now,
        prepare: (r) async => prepareJourneyGpsPath(r),
      );
      addTearDown(() async {
        gps.dispose();
        await source.close();
      });
      await gps.configure(moving(), foreground: true);
      source.points.add(fix(now));
      await features.setEnabled(DeviceFeature.location, false);
      await flush();
      expect(source.points.hasListener, isFalse);
      expect(gps.position, isNull);
      await features.setEnabled(DeviceFeature.location, true);
      await flush();
      expect(source.points.hasListener, isTrue);
      gps.pause();
      await flush();
      expect(source.points.hasListener, isFalse);
      expect(source.service.hasListener, isFalse);
      await gps.retry();
      expect(source.points.hasListener, isTrue);
      await gps.configure(moving(), foreground: false);
      await flush();
      expect(source.points.hasListener, isFalse);
      await gps.configure(moving(), foreground: true);
      expect(source.points.hasListener, isTrue);
      await gps.configure(
        JourneyExecution.fromMap(fixture(state: 'finalizada')),
        foreground: true,
      );
      await flush();
      expect(source.points.hasListener, isFalse);
      expect(source.service.hasListener, isFalse);
      expect(gps.position, isNull);
    },
  );
  test('descarta inicio y recálculo pendientes si la pantalla deja de estar activa', () async {
    final source = _Gps()..pending = Completer<JourneyGpsAccess>();
    final routes = _Routes();
    var now = startTime;
    final gps = JourneyTrackingViewModel(
      source: source,
      routes: routes,
      features: DeviceFeatures(),
      clock: () => now,
      prepare: (r) async => prepareJourneyGpsPath(r),
    );
    addTearDown(() async {
      gps.dispose();
      await source.close();
    });
    final starting = gps.configure(moving(), foreground: true);
    await flush();
    await gps.configure(moving(), foreground: false);
    source.pending!.complete(JourneyGpsAccess.allowed);
    await starting;
    expect(source.points.hasListener, isFalse);
    source.pending = null;
    await gps.configure(moving(), foreground: true);
    source.points.add(fix(now, longitude: -78.647));
    now = now.add(const Duration(seconds: 8));
    source.points.add(fix(now, longitude: -78.647));
    routes.pending = Completer<JourneyCalculation>();
    final result = gps.recalculate();
    await gps.configure(moving(), foreground: false);
    routes.pending!.complete(routes.answer());
    await result;
    expect(gps.alternative, isNull);
    expect(gps.recalculating, isFalse);
  });
  test('GPS apagado/error de stream permite recuperar la lectura sin abrir otra ejecución', () async {
    final source = _Gps()..allowed = JourneyGpsAccess.serviceOff;
    final gps = JourneyTrackingViewModel(
      source: source,
      features: DeviceFeatures(),
      prepare: (r) async => prepareJourneyGpsPath(r),
    );
    addTearDown(() async {
      gps.dispose();
      await source.close();
    });
    await gps.configure(moving(), foreground: true);
    expect(gps.running, isFalse);
    source.allowed = JourneyGpsAccess.allowed;
    source.service.add(true);
    await flush();
    expect(gps.running, isTrue);
    source.points.addError(StateError('Permiso retirado'));
    await flush();
    expect(gps.running, isFalse);
    expect(gps.estimate, isNull);
    await gps.retry();
    expect(gps.running, isTrue);
  });
  testWidgets(
    'marcador no reconstruye FlutterMap; detiene GPS en segundo plano y al cancelar',
    (tester) async {
      final source = _Gps();
      final repo = _Executions();
      final execution = JourneyExecutionViewModel(repo);
      await execution.load();
      final gps = JourneyTrackingViewModel(
        source: source,
        features: DeviceFeatures(),
        clock: () => startTime,
        prepare: (r) async => prepareJourneyGpsPath(r),
      );
      addTearDown(execution.dispose);
      addTearDown(source.close);
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyExecutionView(
            model: execution,
            tracking: gps,
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
      source.points.add(fix(startTime));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('journey-current-position')), findsOneWidget);
      expect(
        identical(map, tester.widget<FlutterMap>(find.byType(FlutterMap))),
        isTrue,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(source.points.hasListener, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      // La cancelación de streams finaliza en el bucle real, fuera de FakeAsync.
      await tester.runAsync(flush);
      await tester.pumpAndSettle();
      expect(
        source.points.hasListener,
        isTrue,
        reason:
            'Accesos: ${source.requests}; estado: ${gps.message}; servicio: ${source.service.hasListener}',
      );
      repo.pending = Completer<ExecutionReading>();
      final closing = execution.act('cancelar');
      await tester.pump();
      expect(
        source.points.hasListener,
        isFalse,
        reason:
            'Se detiene al solicitar el cierre, incluso antes de la respuesta',
      );
      final ended = fixture(state: 'cancelada');
      ended['fin_real_at'] = startTime.toIso8601String();
      repo.pending!.complete(
        ExecutionReading(JourneyExecution.fromMap(ended), startTime),
      );
      await closing;
      await tester.pumpAndSettle();
      expect(source.points.hasListener, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
