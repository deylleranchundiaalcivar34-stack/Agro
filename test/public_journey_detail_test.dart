import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/map_point_picker.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/shared_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_sharing_repository.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_schedule_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/shared_journeys_view.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/visit_request_form.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/visit_requests_view.dart';
import 'package:proyecto_agro/features/profile/presentation/views/public_producer_profile_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'map_panel_test_helpers.dart';
import 'public_producer_profile_test.dart'
    show producer, Journeys, Locations, Products, Contacts, journey;
import 'visit_requests_test.dart' show Repo;

class _Service extends SupabaseService {
  _Service(this.testClient);
  final SupabaseClient testClient;
  @override
  SupabaseClient get client => testClient;
  @override
  User get currentUser => User(
    id: 'buyer',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-01-01T00:00:00Z',
  );
}

class _UnavailableJourneys extends Journeys {
  @override
  Future<Map<String, dynamic>> list() async => throw SchedulingUnavailable();
}

void main() {
  late Journeys journeys;
  late Repo requests;
  setUp(() {
    journeys = Journeys()..rows = [journey('publico', producer)];
    requests = Repo()..actor = 'buyer';
  });
  tearDown(() => requests.events.close());

  Widget profile() => PublicProducerProfileView(
    producerId: producer,
    productsRepository: Products(),
    locationRepository: Locations(),
    contactProfilesRepository: Contacts(),
    journeysRepository: journeys,
    visitRequestsRepository: requests,
    showMapTiles: false,
  );

  Future<void> openJourney(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: profile()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ruta publico'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ruta publico'));
    await tester.pumpAndSettle();
  }

  testWidgets('zona aproximada usa el mapa de solo lectura sin otra pantalla', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: profile()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver zona en el mapa'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<MapPointPicker>(find.byType(MapPointPicker)).readOnly,
      isTrue,
    );
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.textContaining('Zona aproximada publicada'), findsOneWidget);
    await tester.tap(find.text('Ver zona en el mapa'));
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsNothing);
    await tester.tap(find.text('Ver zona en el mapa'));
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'detalle público conserva orden y fechas autorizadas y no expone GPS ni trayecto privado',
    (tester) async {
      final point = (journeys.rows.first['puntos'] as List).first as Map;
      journeys.rows.first['puntos'] = [
        {
          ...point,
          'nombre': 'Mercado A',
          'horario': '2030-01-05T13:00:00Z',
          'tipo_horario': 'planificado',
        },
        {...point, 'nombre': 'Mercado B', 'horario': null},
      ];
      journeys.rows.first['ubicacion'] = {
        'latitud': -1.7,
        'longitud': -78.7,
        'actualizada_at': DateTime.now().toUtc().toIso8601String(),
        'caduca_at': DateTime.now()
            .toUtc()
            .add(const Duration(hours: 1))
            .toIso8601String(),
      };
      journeys.rows.first['estado'] = 'en_curso';
      await openJourney(tester);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Detalle del recorrido'), findsOneWidget);
      expect(find.byKey(const Key('shared-producer-location')), findsNothing);
      expect(find.byTooltip('Centrar ubicación autorizada'), findsNothing);
      expect(find.byType(PolylineLayer), findsNothing);
      await revealPanel(tester, find.text('Mercado B'));
      expect(find.textContaining('2030-01-05 · 08:00'), findsWidgets);
      expect(find.textContaining('Horario planificado'), findsWidgets);
      expect(
        tester.getTopLeft(find.text('Mercado A')).dy,
        lessThan(tester.getTopLeft(find.text('Mercado B')).dy),
      );
      expect(find.textContaining('Horario no compartido'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PublicProducerProfileView), findsOneWidget);
      expect(find.byType(FlutterMap), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'perfil → recorrido → solicitar y consultar visitas reutiliza formularios y regresa sin duplicados',
    (tester) async {
      await openJourney(tester);
      final detailState = tester.state(find.byType(SharedJourneysView));
      await revealPanel(tester, find.text('Solicitar visita'));
      await tester.tap(find.text('Solicitar visita'));
      await tester.tap(find.text('Solicitar visita'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(VisitRequestForm), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(requests.operations, 0);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(SharedJourneysView)), same(detailState));
      await tester.tap(find.byTooltip('Mis solicitudes de visita'));
      await tester.pumpAndSettle();
      expect(find.byType(VisitRequestsView), findsOneWidget);
      expect(requests.reads, greaterThan(0));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(SharedJourneysView)), same(detailState));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'revocación antes de solicitar retira el recorrido y no abre el formulario',
    (tester) async {
      await openJourney(tester);
      await revealPanel(tester, find.text('Solicitar visita'));
      journeys.rows = [];
      await tester.tap(find.text('Solicitar visita'));
      await tester.pumpAndSettle();
      expect(find.byType(VisitRequestForm), findsNothing);
      expect(find.textContaining('acceso revocado'), findsOneWidget);
      expect(requests.operations, 0);
    },
  );

  testWidgets('recorrido cerrado no permite solicitar visitas', (tester) async {
    journeys.rows.first['estado'] = 'completada';
    await tester.pumpWidget(
      MaterialApp(
        home: SharedJourneysView(
          repository: journeys,
          initialJourneyId: 'publico',
          showTiles: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Solicitar visita'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'denegación de solicitudes del servidor prevalece sobre el estado activo',
    (tester) async {
      journeys.rows.first['admite_solicitudes'] = false;
      await openJourney(tester);
      await revealPanel(tester, find.text('Punto publicado'));
      expect(find.text('Solicitar visita'), findsNothing);
    },
  );

  testWidgets('backend pendiente se informa sin ocultar productos públicos', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicProducerProfileView(
          producerId: producer,
          productsRepository: Products(),
          locationRepository: Locations(),
          contactProfilesRepository: Contacts(),
          journeysRepository: _UnavailableJourneys(),
          showMapTiles: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mora pública'), findsOneWidget);
    await tester.ensureVisible(
      find.textContaining('requiere habilitación en el servidor'),
    );
    expect(
      find.textContaining('requiere habilitación en el servidor'),
      findsOneWidget,
    );
    expect(find.byType(SharedJourneysView), findsNothing);
  });

  test(
    'tipos de horario distinguen plan, llegada registrada y contrato antiguo',
    () {
      final point = (journeys.rows.first['puntos'] as List).first as Map;
      for (final entry in {
        'planificado': 'Horario planificado',
        'real': 'Llegada registrada',
        'estimado_actualizado': 'Horario estimado actualizado',
        'desconocido': 'Horario compartido · origen no indicado',
      }.entries) {
        expect(
          SharedJourneyPoint({...point, 'tipo_horario': entry.key}).timeLabel,
          entry.value,
        );
      }
    },
  );

  test('contrato antiguo con nombres requiere actualización; no se infieren identidades', () async {
    var calls = 0;
    final client = SupabaseClient(
      'https://example.invalid',
      'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        calls++;
        return http.Response(
          jsonEncode({
            'recorridos': [journey('publico', 'Nombre antiguo')],
            'servidor_at': DateTime.now().toUtc().toIso8601String(),
          }),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    final repository = JourneySharingRepository(service: _Service(client));
    await expectLater(repository.list(), throwsA(isA<SchedulingUnavailable>()));
    expect(calls, 1);
  });
}
