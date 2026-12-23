import 'map_panel_test_helpers.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/producer_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/producer_journeys_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/journey_planner_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/producer_routes_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/journey_planner_view.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/producer_route_actions.dart';

class _Service extends SupabaseService {
  _Service(this.testClient);
  final SupabaseClient testClient;
  String? owner = 'producer';
  @override
  SupabaseClient get client => testClient;
  @override
  User? get currentUser => owner == null
      ? null
      : User.fromJson({
          'id': owner,
          'aud': 'authenticated',
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
          'created_at': '2026-01-01T00:00:00Z',
        });
}

class _Journeys extends ProducerJourneysRepository {
  final pending = Completer<List<ProducerJourney>>();
  int reads = 0;
  @override
  Future<bool> supportsDrafts() async => false;
  @override
  Future<List<ProducerJourney>> listMine() {
    reads++;
    return pending.future;
  }
}

const stopA = JourneyStop(name: 'Mi finca', point: LatLng(-1.67, -78.65));
const stopB = JourneyStop(
  name: 'Mercado',
  point: LatLng(-1.65, -78.62),
  visitMinutes: 15,
);

class _SavingJourneys extends ProducerJourneysRepository {
  final writes = <JourneyDraft>[];
  bool fail = true;
  @override
  Future<bool> supportsDrafts() async => true;
  @override
  Future<void> saveDraft(JourneyDraft draft) async {
    writes.add(draft);
    if (fail) throw StateError('Sin conexión');
  }
}

void main() {
  test('borrador sin fecha conserva orden y reintentos usan el mismo identificador', () async {
    final parsed = ProducerJourney.fromMap({
      'id_recorrido': 'r',
      'titulo': 'Plan',
      'estado': 'borrador',
      'salida_at': null,
    });
    expect(parsed.departure, isNull);
    final repo = _SavingJourneys();
    final vm = JourneyPlannerViewModel(
      draft: const JourneyDraft(title: 'Plan', stops: [stopA, stopB]),
    );
    addTearDown(vm.dispose);
    await vm.checkPersistence(repo);
    expect(vm.persistent, isTrue);
    expect(await vm.save(repo), isNull);
    expect(vm.error, isNotNull);
    repo.fail = false;
    final saved = await vm.save(repo);
    expect(saved?.id, repo.writes.first.id);
    expect(repo.writes.last.stops, [stopA, stopB]);
    expect(vm.error, isNull);
  });
  test('repositorio guarda todas las paradas mediante una sola RPC', () async {
    var calls = 0;
    const id = '00000000-0000-0000-0000-000000000001';
    final client = SupabaseClient(
      'https://example.supabase.co',
      'fake',
      httpClient: MockClient((r) async {
        calls++;
        expect(r.method, 'POST');
        expect(r.url.path, endsWith('/rpc/rec01_guardar_borrador'));
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        expect(body['p_id_recorrido'], id);
        expect((body['p_paradas'] as List).map((s) => s['nombre']), [
          'Mi finca',
          'Mercado',
        ]);
        return http.Response(
          jsonEncode(id),
          200,
          request: r,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    await ProducerJourneysRepository(service: _Service(client)).saveDraft(
      const JourneyDraft(id: id, title: 'Plan', stops: [stopA, stopB]),
    );
    expect(calls, 1);
  });
  testWidgets('añadir sigue accesible con doce paradas en pantalla pequeña', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyPlannerView(
          showTiles: false,
          draft: JourneyDraft(
            title: 'Completo',
            stops: List.generate(
              12,
              (i) => JourneyStop(
                name: 'Lugar $i',
                point: LatLng(-1.67 + i * .001, -78.65),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await revealPanel(tester, find.text('12 puntos'));
    expect(find.text('12 puntos').hitTestable(), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, '12 puntos'),
          )
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  test('reordena sin perder ubicaciones, limite y copia independiente', () {
    final vm = JourneyPlannerViewModel(
      draft: const JourneyDraft(title: 'Ruta', stops: [stopA, stopB]),
    );
    addTearDown(vm.dispose);
    expect(vm.role(0), 'Origen');
    expect(vm.role(1), 'Destino');
    expect(vm.canKeep, isTrue);
    vm.reorder(0, 2);
    expect(vm.stops.first, stopB);
    expect(vm.label(0), 'A');
    vm.move(1, -1);
    expect(vm.stops.first, stopA);
    final snapshot = vm.snapshot();
    vm.edit(0, stopA.copyWith(name: 'Otro', visitMinutes: 25));
    expect(snapshot.stops.first.name, 'Mi finca');
    expect(vm.stops.first.visitMinutes, 25);
    for (var i = 0; i < 20; i++) {
      vm.add(JourneyStop(name: 'Lugar $i', point: stopA.point));
    }
    expect(vm.stops.length, 12);
    expect(vm.canAdd, isFalse);
    vm.remove(0);
    expect(vm.stops.length, 11);
    expect(vm.canAdd, isTrue);
  });
  test(
    'consultas compartidas y proxima salida solo entre publicadas futuras',
    () async {
      final repo = _Journeys(), vm = ProducerRoutesViewModel(_Journeys());
      vm.dispose();
      final model = ProducerRoutesViewModel(repo);
      addTearDown(model.dispose);
      final first = model.load(), second = model.load();
      expect(repo.reads, 1);
      repo.pending.complete([
        ProducerJourney(
          id: '1',
          title: 'Borrador',
          status: 'borrador',
          departure: DateTime.now().add(const Duration(days: 1)),
          stops: const [],
        ),
        ProducerJourney(
          id: '2',
          title: 'Salida',
          status: 'publicado',
          departure: DateTime.now().add(const Duration(days: 2)),
          stops: const [stopA],
        ),
        ProducerJourney(
          id: '3',
          title: 'Pasada',
          status: 'publicado',
          departure: DateTime(2020),
          stops: const [],
        ),
      ]);
      await Future.wait([first, second]);
      expect(model.next?.id, '2');
    },
  );
  test('repositorio consulta solo al propietario, ordena paradas y rechaza cambio de cuenta', () async {
    late _Service service;
    bool change = false;
    final client = SupabaseClient(
      'https://example.supabase.co',
      'fake',
      httpClient: MockClient((r) async {
        expect(r.method, 'GET');
        expect(r.url.queryParameters['id_productor'], 'eq.producer');
        expect(r.url.path, endsWith('/recorridos'));
        if (change) service.owner = 'other';
        return http.Response(
          jsonEncode([
            {
              'id_recorrido': 'r',
              'titulo': 'Mi ruta',
              'estado': 'borrador',
              'salida_at': '2026-12-12T12:00:00Z',
              'distancia_metros': null,
              'duracion_segundos': null,
              'recorrido_paradas': [
                {
                  'nombre': 'B',
                  'orden': 1,
                  'latitud': -1.65,
                  'longitud': -78.62,
                  'duracion_visita_minutos': 15,
                },
                {
                  'nombre': 'A',
                  'orden': 0,
                  'latitud': -1.67,
                  'longitud': -78.65,
                  'duracion_visita_minutos': 0,
                },
              ],
            },
          ]),
          200,
          request: r,
        );
      }),
    );
    service = _Service(client);
    addTearDown(client.dispose);
    final repo = ProducerJourneysRepository(service: service);
    final rows = await repo.listMine();
    expect(rows.single.stops.map((s) => s.name), ['A', 'B']);
    expect(rows.single.distanceMeters, isNull);
    change = true;
    await expectLater(repo.listMine(), throwsStateError);
    service.owner = null;
    await expectLater(repo.listMine(), throwsStateError);
  });
  testWidgets('planificador sin ruta ficticia, marcadores y copia de sesion', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: JourneyPlannerView(
          showTiles: false,
          draft: JourneyDraft(title: 'Plan privado', stops: [stopA, stopB]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(PolylineLayer), findsNothing);
    final markers = tester
        .widgetList<MarkerLayer>(find.byType(MarkerLayer))
        .last;
    expect(markers.markers.map((m) => m.point), [stopA.point, stopB.point]);
    await revealPanel(tester, find.text('Calcular recorrido'));
    expect(find.text('Calcular recorrido'), findsOneWidget);
    expect(find.textContaining('no disponible'), findsOneWidget);
    expect(find.text('Añadir parada'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'acciones privadas abren un panel compacto y ejecutan una sola opcion',
    (tester) async {
      var saves = 0, creates = 0, lists = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProducerRouteActions(
              onSavePoint: () => saves++,
              onCreate: () => creates++,
              onList: () => lists++,
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Recorridos del productor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Crear recorrido'));
      await tester.pumpAndSettle();
      expect(creates, 1);
      expect(saves, 0);
      expect(lists, 0);
    },
  );
  testWidgets(
    'elige parada en mapa, valida nombre y minutos y conserva coordenadas',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(home: JourneyPlannerView(showTiles: false)),
      );
      await tester.pumpAndSettle();
      await revealPanel(tester, find.text('Elegir origen'));
      expect(find.text('Elegir origen'), findsOneWidget);
      expect(find.text('Guardar borrador'), findsNothing);
      expect(find.text('Nombre del recorrido'), findsNothing);
      await tester.tap(find.text('Elegir origen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seleccionar en el mapa'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelar selección').hitTestable(), findsOneWidget);
      expect(find.text('Elegir origen'), findsNothing);
      await tester.tap(find.text('Cancelar selección'));
      await tester.pumpAndSettle();
      expect(find.text('Elegir origen').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Elegir origen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seleccionar en el mapa'));
      await tester.pumpAndSettle();
      final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
      map.options.onTap!(
        const TapPosition(Offset.zero, Offset.zero),
        stopA.point,
      );
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      );
      await tester.tap(find.text('Usar parada'));
      await tester.pump();
      expect(find.text('Escribe un nombre.'), findsOneWidget);
      await tester.enterText(fields.first, 'Mi finca');
      await tester.tap(find.text('15 min'));
      await tester.tap(find.text('Usar parada'));
      await tester.pumpAndSettle();
      final markers = tester
          .widgetList<MarkerLayer>(find.byType(MarkerLayer))
          .last;
      expect(markers.markers.single.point, stopA.point);
      await revealPanel(tester, find.text('Origen del recorrido'));
      expect(find.text('Origen del recorrido'), findsOneWidget);
      expect(find.byTooltip('Arrastrar parada A'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  testWidgets('conservar devuelve el borrador privado a la pantalla anterior', (
    tester,
  ) async {
    JourneyDraft? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.push<JourneyDraft>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const JourneyPlannerView(
                      showTiles: false,
                      draft: JourneyDraft(
                        title: 'Mi plan',
                        stops: [stopA, stopB],
                      ),
                    ),
                  ),
                );
              },
              child: const Text('Abrir plan'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Opciones del recorrido'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar borrador'));
    await tester.pumpAndSettle();
    expect(result?.title, 'Mi plan');
    expect(result?.stops, [stopA, stopB]);
    expect(find.text('Abrir plan'), findsOneWidget);
  });
}
