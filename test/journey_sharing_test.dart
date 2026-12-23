import 'map_panel_test_helpers.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/core/behavior/device_features.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/journey_schedule.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/shared_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_sharing_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/journey_sharing_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/journey_tracking_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/journey_share_form.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/shared_journeys_view.dart';

import 'journey_execution_test.dart' show fixture, startTime;

JourneyShareAuthorization config({
  int version = 1,
  bool active = true,
  bool location = false,
}) => JourneyShareAuthorization(
  id: 'public-id',
  version: version,
  active: active,
  location: location,
  title: 'Visitas comerciales',
  selection: [
    {'orden': 1, 'etiqueta': 'Mercado', 'horario': false},
  ],
);
Map<String, dynamic> publicData() => {
  'servidor_at': startTime.toIso8601String(),
  'recorridos': [
    {
      'id': 'public-id',
      'productor': 'Productor público',
      'titulo': 'Visitas comerciales',
      'estado': 'en_curso',
      'puntos': [
        {
          'nombre': 'Mercado',
          'latitud': -1.68,
          'longitud': -78.65,
          'horario': null,
          'estado': 'pendiente',
        },
      ],
      'ubicacion': {
        'latitud': -1.675,
        'longitud': -78.65,
        'actualizada_at': startTime.toIso8601String(),
        'caduca_at': startTime
            .add(const Duration(seconds: 35))
            .toIso8601String(),
      },
    },
  ],
};

class _Repo extends JourneySharingRepository {
  JourneyShareAuthorization? owner;
  bool offline = false;
  int reads = 0;
  Completer<Map<String, dynamic>>? pendingList;
  Completer<bool>? pendingClaim, pendingPosition;
  final events = StreamController<JourneySharingSignal>.broadcast(sync: true);
  final uploads = <LatLng>[], sessions = <bool>[];
  List<Map<String, dynamic>>? selected;
  bool? savedActive;
  @override
  Future<JourneyShareAuthorization?> authorization(String execution) async {
    if (offline) throw StateError('Sin red');
    return owner;
  }

  @override
  Future<JourneyShareAuthorization> save(
    String execution, {
    int? version,
    required bool active,
    required bool location,
    required String title,
    required List<Map<String, dynamic>> points,
  }) async {
    if (offline) throw StateError('Sin red');
    selected = points;
    savedActive = active;
    return owner = JourneyShareAuthorization(
      id: 'public-id',
      version: (version ?? 0) + 1,
      active: active,
      location: location,
      title: title,
      selection: points,
    );
  }

  @override
  Future<bool> session(String e, int version, String token, bool active) async {
    sessions.add(active);
    if (offline) throw StateError('Sin red');
    return active ? (pendingClaim?.future ?? true) : true;
  }

  @override
  Future<bool> position(
    String e,
    int version,
    String token,
    double lat,
    double lon,
    double accuracy,
    DateTime captured,
  ) async {
    uploads.add(LatLng(lat, lon));
    if (offline) throw StateError('Sin red');
    return pendingPosition?.future ?? true;
  }

  @override
  Future<Map<String, dynamic>> list() async {
    reads++;
    if (offline) throw StateError('Sin red');
    return pendingList?.future ?? publicData();
  }

  @override
  Stream<JourneySharingSignal> changes({
    String topic = 'agro-recorridos-compartidos',
  }) => events.stream;
}

class _Gps extends JourneyTrackingViewModel {
  _Gps() : super(features: DeviceFeatures());
  LatLng point = const LatLng(-1.675, -78.65);
  DateTime captured = startTime;
  bool valid = true;
  @override
  bool get fresh => valid;
  @override
  LatLng? get position => point;
  @override
  double? get accuracy => 10;
  @override
  DateTime? get sampleTime => captured;
  void move(DateTime time, {double latitude = -1.675}) {
    point = LatLng(latitude, -78.65);
    captured = time;
    notifyListeners();
  }
}

Future<void> flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  test('productor compartido muestra nombre público y conserva identidad sin exponerla', () {
    final raw = Map<String, dynamic>.from(
      (publicData()['recorridos'] as List).first,
    );
    const id = '00000000-0000-0000-0000-000000000001';
    final anonymous = SharedJourney({...raw, 'productor': id});
    expect(anonymous.producer, 'Productor');
    expect(anonymous.producerId, id);
    final named = SharedJourney({
      ...raw,
      'productor': id,
      'nombre_productor': 'Finca pública',
    });
    expect(named.producer, 'Finca pública');
    expect(named.producerId, id);
  });
  testWidgets(
    'visitas terminadas no aparecen como próximas y un fallo no es un vacío',
    (tester) async {
      final data = publicData();
      data['recorridos'][0]['puntos'][0]['estado'] = 'completada';
      final repo = _Repo()
        ..pendingList = (Completer<Map<String, dynamic>>()..complete(data));
      await tester.pumpWidget(
        MaterialApp(
          home: SharedJourneysView(repository: repo, showTiles: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sin visitas pendientes'), findsOneWidget);
      expect(find.text('Mercado'), findsNothing);
      final list = tester.widget<ListView>(find.byType(ListView));
      expect(list.physics, isA<AlwaysScrollableScrollPhysics>());
      repo.offline = true;
      await tester.tap(find.byTooltip('Actualizar visitas'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sin conexión o acceso'), findsOneWidget);
      expect(
        find.text('No hay recorridos compartidos disponibles.'),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
      await repo.events.close();
    },
  );

  testWidgets(
    'detalle compartido conserva mapa y oculta el GPS caducado incluso con texto ampliado',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repo();
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: SharedJourneysView(repository: repo, showTiles: false,
            showLiveLocation: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Productor público'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Productor público'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shared-producer-location')), findsOneWidget);
      expect(tester.getSize(find.byType(FlutterMap)).height, greaterThan(200));
      expect(find.byType(PolylineLayer), findsNothing);
      final stale = publicData();
      stale['recorridos'][0]['ubicacion']['caduca_at'] = startTime
          .subtract(const Duration(seconds: 1))
          .toIso8601String();
      repo.pendingList = Completer<Map<String, dynamic>>()..complete(stale);
      await tester.tap(find.byTooltip('Actualizar visitas'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shared-producer-location')), findsNothing);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await repo.events.close();
    },
  );
  testWidgets(
    'compartición conserva aplicar y revocar con teclado y texto ampliado',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repo()..owner = config(location: true);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(2),
              viewInsets: const EdgeInsets.only(bottom: 260),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: JourneyShareForm(
            execution: JourneyExecution.fromMap(fixture()),
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Aplicar autorización').hitTestable(), findsOneWidget);
      expect(find.text('Dejar de compartir').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await repo.events.close();
    },
  );
  testWidgets(
    'dejar de compartir revoca visitas y ubicación con nombres incompletos',
    (tester) async {
      final repo = _Repo()..owner = config(location: true);
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyShareForm(
            execution: JourneyExecution.fromMap(fixture()),
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      expect(find.text('Dejar de compartir').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Dejar de compartir'));
      await tester.pumpAndSettle();
      expect(repo.savedActive, isFalse);
      expect(repo.owner!.location, isFalse);
      expect(repo.selected, config().selection);
      expect(find.textContaining('Elige al menos un punto'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await repo.events.close();
    },
  );
  testWidgets('compartición conserva cambios al cancelar el regreso', (
    tester,
  ) async {
    final repo = _Repo()..owner = config();
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyShareForm(
          execution: JourneyExecution.fromMap(fixture()),
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Nuevo título');
    tester.testTextInput.hide();
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('¿Descartar cambios?'), findsOneWidget);
    await tester.tap(find.text('Seguir editando'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo título'), findsOneWidget);
    expect(repo.savedActive, isNull);
    await tester.pumpWidget(const SizedBox());
    await repo.events.close();
  });
  test(
    'revocación utiliza solo campos persistidos y apaga también la ubicación',
    () async {
      final repo = _Repo()..owner = config(location: true);
      await repo.revoke('execution');
      expect(repo.savedActive, isFalse);
      expect(repo.owner!.location, isFalse);
      expect(repo.selected, config().selection);
      repo.offline = true;
      await expectLater(repo.revoke('execution'), throwsStateError);
      await repo.events.close();
    },
  );
  testWidgets('revocar no valida nombres vacíos ni exige seleccionar puntos', (
    tester,
  ) async {
    final repo = _Repo()..owner = config(location: true);
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyShareForm(
          execution: JourneyExecution.fromMap(fixture()),
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '');
    await tester.tap(find.byType(SwitchListTile));
    await tester.ensureVisible(find.text('B · Punto 2'));
    await tester.tap(find.text('B · Punto 2'));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Aplicar autorización'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Aplicar autorización'));
    await tester.pumpAndSettle();
    expect(repo.savedActive, isFalse);
    expect(repo.owner!.location, isFalse);
    expect(find.textContaining('Elige al menos un punto'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await repo.events.close();
  });
  test(
    'una respuesta en vuelo no restaura visitas después de una revocación',
    () async {
      final repo = _Repo()..pendingList = Completer<Map<String, dynamic>>();
      final old = repo.pendingList!;
      final buyer = SharedJourneysViewModel(repo);
      addTearDown(() async {
        buyer.dispose();
        await repo.events.close();
      });
      buyer.visible(true);
      await flush();
      repo.events.add(
        const JourneySharingSignal(id: 'public-id', revoked: true),
      );
      repo.pendingList = null;
      repo.offline = true;
      await buyer.load();
      old.complete(publicData());
      await flush();
      expect(buyer.rows, isEmpty);
    },
  );
  test('privado por defecto; autorización expresa y envíos limitados por movimiento y tiempo', () async {
    final repo = _Repo(), gps = _Gps();
    var now = startTime;
    final model = JourneySharingViewModel(repo, gps, clock: () => now);
    final e = JourneyExecution.fromMap(fixture());
    addTearDown(() async {
      model.dispose();
      gps.dispose();
      await repo.events.close();
    });
    await model.configure(e, foreground: true);
    await flush();
    expect(repo.uploads, isEmpty);
    repo.owner = config();
    await model.refresh();
    gps.move(now);
    await flush();
    expect(repo.uploads, isEmpty);
    await model.location(true);
    await flush();
    expect(repo.uploads.length, 1);
    now = now.add(const Duration(seconds: 5));
    gps.move(now, latitude: -1.676);
    await flush();
    expect(repo.uploads.length, 1);
    now = now.add(const Duration(seconds: 7));
    gps.move(now, latitude: -1.677);
    await flush();
    expect(repo.uploads.length, 2);
    now = now.add(const Duration(seconds: 12));
    gps.move(now, latitude: -1.677);
    await flush();
    expect(repo.uploads.length, 2);
    now = now.add(const Duration(seconds: 12));
    gps.move(now, latitude: -1.677);
    await flush();
    expect(repo.uploads.length, 3, reason: 'Heartbeat sin guardar historial');
    await model.configure(e, foreground: false);
    await flush();
    expect(repo.sessions.last, isFalse);
    now = now.add(const Duration(seconds: 30));
    gps.move(now, latitude: -1.678);
    await flush();
    expect(repo.uploads.length, 3);
  });
  test('revocación externa y cierre detienen la publicación sin reactivar cargas tardías', () async {
    final repo = _Repo()..owner = config(location: true), gps = _Gps();
    var now = startTime;
    repo.pendingPosition = Completer<bool>();
    final model = JourneySharingViewModel(repo, gps, clock: () => now);
    final e = JourneyExecution.fromMap(fixture());
    addTearDown(() async {
      model.dispose();
      gps.dispose();
      await repo.events.close();
    });
    await model.configure(e, foreground: true);
    expect(
      repo.uploads,
      isEmpty,
      reason: 'Reabrir no reactiva el GPS público por sí solo',
    );
    await model.location(true);
    await flush();
    expect(repo.uploads.length, 1);
    repo.owner = config(version: 3, active: false);
    repo.events.add(
      const JourneySharingSignal(id: 'public-id', version: 3, revoked: true),
    );
    await flush();
    repo.pendingPosition!.complete(true);
    await flush();
    expect(model.sharingLocation, isFalse);
    now = now.add(const Duration(seconds: 40));
    gps.move(now, latitude: -1.68);
    await flush();
    expect(repo.uploads.length, 1);
    await model.configure(
      JourneyExecution.fromMap(fixture(state: 'finalizada')),
      foreground: true,
    );
    expect(repo.events.hasListener, isFalse);
  });
  test('una sesión pendiente no envía coordenadas después de pasar a segundo plano', () async {
    final repo = _Repo()
          ..owner = config(location: true)
          ..pendingClaim = Completer<bool>(),
        gps = _Gps();
    final model = JourneySharingViewModel(repo, gps);
    final e = JourneyExecution.fromMap(fixture());
    addTearDown(() async {
      model.dispose();
      gps.dispose();
      await repo.events.close();
    });
    await model.configure(e, foreground: true);
    await model.location(true);
    await flush();
    expect(repo.sessions, [true]);
    await model.configure(e, foreground: false);
    repo.pendingClaim!.complete(true);
    await flush();
    expect(repo.uploads, isEmpty);
    expect(repo.sessions.last, isFalse);
  });
  test('desactivar sin red bloquea envíos y comunica que la revocación no se confirmó', () async {
    final repo = _Repo()..owner = config(location: true), gps = _Gps();
    var now = startTime;
    final model = JourneySharingViewModel(repo, gps, clock: () => now);
    addTearDown(() async {
      model.dispose();
      gps.dispose();
      await repo.events.close();
    });
    await model.configure(
      JourneyExecution.fromMap(fixture()),
      foreground: true,
    );
    await model.location(true);
    await flush();
    repo.offline = true;
    await model.location(false);
    expect(model.sharingLocation, isFalse);
    expect(model.error, contains('35 segundos'));
    now = now.add(const Duration(seconds: 30));
    gps.move(now, latitude: -1.68);
    await flush();
    expect(repo.uploads.length, 1);
  });
  test('el comprador oculta posiciones caducadas y retira de inmediato una visita revocada', () async {
    final repo = _Repo();
    final buyer = SharedJourneysViewModel(repo);
    addTearDown(() async {
      buyer.dispose();
      await repo.events.close();
    });
    buyer.visible(true);
    await flush();
    expect(buyer.rows.length, 1);
    final row = buyer.rows.single;
    expect(row.visibleLocation(startTime), isNotNull);
    expect(
      row.visibleLocation(startTime.add(const Duration(seconds: 36))),
      isNull,
    );
    repo.events.add(const JourneySharingSignal(id: 'public-id', revoked: true));
    expect(buyer.rows, isEmpty);
    repo.offline = true;
    await buyer.load();
    expect(buyer.rows, isEmpty);
    expect(buyer.error, contains('Sin conexión'));
  });
  test(
    'respuestas antiguas y desconexión Realtime no recuperan datos ocultos',
    () async {
      final repo = _Repo()..pendingList = Completer<Map<String, dynamic>>();
      final buyer = SharedJourneysViewModel(repo);
      addTearDown(() async {
        buyer.dispose();
        await repo.events.close();
      });
      buyer.visible(true);
      await flush();
      buyer.visible(false);
      repo.pendingList!.complete(publicData());
      await flush();
      expect(buyer.rows, isEmpty);
      repo.pendingList = null;
      buyer.visible(true);
      await flush();
      expect(buyer.rows.length, 1);
      repo.events.add(const JourneySharingSignal(disconnected: true));
      expect(buyer.rows, isEmpty);
      expect(buyer.error, contains('Realtime'));
    },
  );
  testWidgets(
    'autorizar requiere nombres públicos y no copia los nombres privados',
    (tester) async {
      final repo = _Repo();
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyShareForm(
            execution: JourneyExecution.fromMap(fixture()),
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Visitas comerciales'), findsOneWidget);
      expect(find.text('Ruta de prueba'), findsNothing);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pump();
      await tester.ensureVisible(find.text('B · Punto 2'));
      await tester.tap(find.text('B · Punto 2'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).at(1), 'Mercado público');
      tester.testTextInput.hide();
      await tester.scrollUntilVisible(
        find.text('Aplicar autorización'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Aplicar autorización'));
      await tester.pumpAndSettle();
      expect(repo.savedActive, isTrue);
      expect(repo.selected, [
        {'orden': 1, 'etiqueta': 'Mercado público', 'horario': false},
      ]);
      await tester.pumpWidget(const SizedBox());
      await repo.events.close();
    },
  );
  testWidgets(
    'el mapa del comprador solo muestra puntos autorizados y se retira al revocar',
    (tester) async {
      final repo = _Repo();
      await tester.pumpWidget(
        MaterialApp(
          home: SharedJourneysView(repository: repo, showTiles: false),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Productor público'));
      await tester.tap(find.text('Productor público'));
      await tester.pumpAndSettle();
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byType(PolylineLayer), findsNothing);
      await revealPanel(tester, find.text('Mercado'));
      expect(find.text('Mercado'), findsOneWidget);
      expect(find.textContaining('Punto 1'), findsNothing);
      repo.offline = true;
      repo.events.add(
        const JourneySharingSignal(id: 'public-id', revoked: true),
      );
      await tester.pump();
      expect(find.byType(FlutterMap), findsNothing);
      expect(find.textContaining('acceso revocado'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await repo.events.close();
    },
  );
}
