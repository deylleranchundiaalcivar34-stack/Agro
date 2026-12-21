import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/visit_request.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/producer_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/visit_requests_repository.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_schedule_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/visit_requests_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/visit_requests_view.dart';
import 'package:proyecto_agro/features/chat/utils/chat_notification_route.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/shared_journey.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/visit_request_form.dart';

import 'journey_sharing_test.dart' show publicData;

class _PublicService extends SupabaseService {
  _PublicService(this.testClient);
  final SupabaseClient testClient;
  String? owner = 'producer';
  @override
  SupabaseClient get client => testClient;
  @override
  User? get currentUser => owner == null
      ? null
      : User(
          id: owner!,
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        );
}

const requestId = '00000000-0000-0000-0000-000000000070';
Map<String, dynamic> row({
  String state = 'pendiente',
  String proposer = 'buyer',
}) => {
  'id_solicitud': requestId,
  'id_comprador': 'buyer',
  'id_productor': 'producer',
  'id_proponente': proposer,
  'nombre_lugar': 'Tienda de prueba',
  'estado': state,
  'version': 1,
  'duracion_minutos': 15,
  'horario_at': '2030-01-05T13:00:00Z',
  'latitud': -1.67,
  'longitud': -78.65,
};

class Repo extends VisitRequestsRepository {
  bool messageSupported = false;
  @override
  Future<bool> supportsVisitMessage() async => messageSupported;
  @override
  Future<String?> publicBuyerName() async => 'Compradora pública';
  String? publicName = 'Productora pública';
  @override
  Future<String?> publicProducerName(String producer) async => publicName;
  String actor = 'producer';
  final events = StreamController<void>.broadcast();
  int reads = 0, operations = 0;
  bool unavailable = false, fail = false;
  String? lastId;
  String? lastAction;
  Map<String, dynamic>? created;
  List<VisitRequest> records = [VisitRequest.fromMap(row())];
  Completer<List<VisitRequest>>? pending;
  @override
  String get account => actor;
  @override
  Stream<void> changes() => events.stream;
  @override
  Future<List<VisitRequest>> list({String? id}) async {
    reads++;
    lastId = id;
    if (unavailable) throw SchedulingUnavailable();
    if (fail) throw StateError('Sin red');
    return pending?.future ?? records;
  }

  @override
  Future<void> respond(
    VisitRequest request,
    String action, {
    DateTime? time,
  }) async {
    lastAction = action;
    operations++;
    records = [VisitRequest.fromMap(row(state: 'aceptada'))];
  }

  @override
  Future<void> create({
    required String id,
    required String sharedId,
    required String name,
    required double latitude,
    required double longitude,
    required DateTime time,
    required int minutes,
    String? message,
  }) async {
    operations++;
    created = {
      'id': id,
      'shared': sharedId,
      'name': name,
      'latitude': latitude,
      'longitude': longitude,
      'time': time,
      'minutes': minutes,
      'message': message,
    };
  }
}

void main() {
  testWidgets(
    'solicitar visita muestra nombre público o rol, nunca identificador',
    (tester) async {
      for (final publicName in <String?>['Productora pública', null]) {
        final repo = Repo()..publicName = publicName;
        final journey = SharedJourney({
          ...Map<String, dynamic>.from(
            (publicData()['recorridos'] as List).first,
          ),
          'productor': requestId,
        });
        await tester.pumpWidget(
          MaterialApp(
            home: VisitRequestForm(
              journey: journey,
              repository: repo,
              showTiles: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Para ${publicName ?? 'Productor'}'), findsOneWidget);
        expect(find.textContaining(requestId), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await repo.events.close();
      }
    },
  );
  test('nombre público consulta solo el campo público y descarta cambios de sesión', () async {
    late _PublicService service;
    var logout = false;
    final client = SupabaseClient(
      'https://example.supabase.co',
      'public',
      httpClient: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, endsWith('/perfiles_contacto_publicos'));
        expect(request.url.queryParameters['select'], 'nombre_publico');
        expect(request.url.queryParameters['id_usuario'], 'eq.$requestId');
        if (logout) service.owner = null;
        return http.Response(
          jsonEncode({'nombre_publico': 'Nombre público'}),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    service = _PublicService(client);
    final repo = VisitRequestsRepository(service: service);
    expect(await repo.publicProducerName(requestId), 'Nombre público');
    logout = true;
    expect(await repo.publicProducerName(requestId), isNull);
    await client.dispose();
  });
  testWidgets(
    'contraparte pública y horario alternativo se responden con confirmación para ambos roles',
    (tester) async {
      for (final actor in ['producer', 'buyer']) {
        final repo = Repo()..actor = actor;
        repo.records = [
          VisitRequest.fromMap({
            ...row(
              state: 'alternativa',
              proposer: actor == 'producer' ? 'buyer' : 'producer',
            ),
            'nombre_comprador': 'Compradora pública',
            'nombre_productor': 'Productor público',
          }),
        ];
        await tester.pumpWidget(
          MaterialApp(
            home: VisitRequestsView(repository: repo, showTiles: false),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            actor == 'producer'
                ? 'Comprador · Compradora pública'
                : 'Productor · Productor público',
          ),
          findsOneWidget,
        );
        expect(find.text('Horario alternativo'), findsOneWidget);
        expect(find.text('Proponer otro horario'), findsOneWidget);
        expect(find.text('Rechazar'), findsOneWidget);
        expect(find.text(requestId), findsNothing);
        await tester.tap(find.text('Aceptar horario'));
        await tester.pumpAndSettle();
        expect(repo.operations, 0);
        await tester.tap(find.text('Confirmar'));
        await tester.pumpAndSettle();
        expect(repo.lastAction, 'aceptar');
        expect(find.text('Aceptada'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await repo.events.close();
      }
    },
  );

  testWidgets(
    'solicitud conserva mapa, horario futuro y envío con teclado y texto ampliado',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = Repo()..actor = 'buyer';
      final journey = SharedJourney(
        Map<String, dynamic>.from((publicData()['recorridos'] as List).first),
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(2),
              viewInsets: const EdgeInsets.only(bottom: 240),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: VisitRequestForm(
            journey: journey,
            repository: repo,
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      const selected = LatLng(-1.7, -78.6);
      tester.widget<FlutterMap>(find.byType(FlutterMap)).options.onTap!(
        const TapPosition(Offset.zero, Offset.zero),
        selected,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(TextFormField));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Mi tienda');
      await tester.pumpAndSettle();
      expect(find.text('Enviar solicitud').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Enviar solicitud'));
      await tester.pumpAndSettle();
      expect(repo.operations, 0);
      await tester.ensureVisible(find.text('Confirmar solicitud'));
      await tester.tap(find.text('Confirmar solicitud'));
      await tester.pumpAndSettle();
      expect(repo.operations, 1);
      expect(repo.created!['name'], 'Mi tienda');
      expect(repo.created!['latitude'], selected.latitude);
      expect(repo.created!['longitude'], selected.longitude);
      expect(
        (repo.created!['time'] as DateTime).isAfter(DateTime.now()),
        isTrue,
      );
      expect(repo.created!['minutes'], 15);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await repo.events.close();
    },
  );
  test('nombres públicos en lote, respaldo por rol y descarte al cambiar de cuenta', () async {
    late _PublicService service;
    var profiles = 0, denied = false, logout = false;
    final queries = <http.Request>[];
    final client = SupabaseClient(
      'https://test.supabase.co',
      'test-public-key',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/rpc/rec06_listar')) {
          return http.Response(
            jsonEncode([
              row(),
              {...row(), 'id_solicitud': 'other'},
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        queries.add(request);
        final counterpart = service.owner == 'producer' ? 'buyer' : 'producer';
        profiles++;
        if (logout) service.owner = null;
        if (denied) {
          return http.Response(
            '{"code":"42501","message":"denied"}',
            403,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode([
            {'id_usuario': counterpart, 'nombre_publico': 'Nombre público'},
          ]),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    service = _PublicService(client);
    addTearDown(client.dispose);
    final repo = VisitRequestsRepository(service: service);
    final producer = await repo.list();
    expect(queries.length, 1);
    expect(queries.single.url.path, endsWith('/perfiles_contacto_publicos'));
    expect(queries.single.method, 'GET');
    expect(
      queries.single.url.queryParameters['select'],
      'id_usuario,nombre_publico',
    );
    expect(queries.single.url.queryParameters['id_usuario'], contains('buyer'));
    expect(
      queries.single.url.queryParameters['id_usuario'],
      isNot(contains('producer')),
    );
    expect(producer.length, 2);
    expect(producer.every((r) => r.buyerName == 'Nombre público'), isTrue);
    expect(profiles, 1);
    service.owner = 'buyer';
    expect((await repo.list()).first.producerName, 'Nombre público');
    denied = true;
    expect((await repo.list()).first.producerName, isNull);
    denied = false;
    logout = true;
    await expectLater(repo.list(), throwsStateError);
  });
  test('Alternativas requieren aceptación de la contraparte y estados terminales bloquean acciones', () {
    final pending = VisitRequest.fromMap(row());
    expect(pending.canAccept('producer'), isTrue);
    expect(pending.canAccept('buyer'), isFalse);
    expect(pending.canAccept('other'), isFalse);
    final alternative = VisitRequest.fromMap(
      row(state: 'alternativa', proposer: 'producer'),
    );
    expect(alternative.canAccept('buyer'), isTrue);
    expect(alternative.canAccept('producer'), isFalse);
    expect(
      VisitRequest.fromMap(row(state: 'cancelada')).canCancel('buyer'),
      isFalse,
    );
    expect(
      VisitRequest.fromMap({...row(state: 'aceptada'), 'incorporada': true})
          .canCancel('buyer'),
      isTrue,
    );
  });
  test('Parada conserva vínculo al editar y serializar datos recibidos', () {
    final stop = JourneyStop.fromMap({
      ...row(),
      'nombre': 'Tienda',
      'id_solicitud_visita': requestId,
    });
    expect(stop.copyWith(visitMinutes: 20).visitRequestId, requestId);
  });
  test('Aviso abre solicitud exacta; payload inválido no navega', () async {
    expect(
      await chatNotificationRoute(
        kind: 'visit_request',
        visitRequestId: requestId,
      ),
      '${AppRoutes.visitRequests}?solicitud=$requestId',
    );
    expect(
      await chatNotificationRoute(
        kind: 'visit_request',
        visitRequestId: '../chat',
      ),
      isNull,
    );
  });
  test(
    'Carga coalescente, notificaciones Realtime, reconexión y limpieza',
    () async {
      final repo = Repo(), completion = Completer<List<VisitRequest>>();
      repo.pending = completion;
      final model = VisitRequestsViewModel(repo, selectedId: requestId);
      model.visible(true);
      await model.load();
      expect(repo.reads, 1);
      repo.pending = null;
      completion.complete(repo.records);
      await Future<void>.delayed(Duration.zero);
      expect(repo.reads, 2);
      expect(repo.lastId, requestId);
      repo.events.add(null);
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(repo.reads, 3);
      model.visible(false);
      repo.events.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(repo.reads, 3);
      model.visible(true);
      await Future<void>.delayed(Duration.zero);
      expect(repo.reads, 4);
      model.dispose();
      await repo.events.close();
    },
  );
  testWidgets('Realtime agrupa ráfagas y no recarga al ocultar o liberar', (
    tester,
  ) async {
    final repo = Repo();
    final model = VisitRequestsViewModel(repo);
    model.visible(true);
    await tester.pump();
    expect(repo.reads, 1);
    for (var i = 0; i < 20; i++) {
      repo.events.add(null);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(repo.reads, 2);
    final gate = Completer<void>();
    final sending = model.run(() => gate.future);
    repo.events.add(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    gate.complete();
    await sending;
    expect(repo.reads, 3, reason: 'Una sola lectura posterior al envío.');
    repo.events.add(null);
    await tester.pump();
    model.visible(false);
    await tester.pump(const Duration(milliseconds: 150));
    expect(repo.reads, 3);
    model.visible(true);
    await tester.pump();
    expect(repo.reads, 4);
    repo.events.add(null);
    await tester.pump();
    model.dispose();
    await tester.pump(const Duration(milliseconds: 150));
    expect(repo.reads, 4);
    expect(repo.events.hasListener, isFalse);
    await repo.events.close();
  });
  test('Operaciones concurrentes bloqueadas y servidor no habilitado tratado explícitamente', () async {
    final repo = Repo(), model = VisitRequestsViewModel(Repo());
    final gate = Completer<void>();
    final first = model.run(() => gate.future);
    expect(
      await model.run(() async {
        throw StateError('No debe ejecutarse');
      }),
      isFalse,
    );
    gate.complete();
    expect(await first, isTrue);
    model.dispose();
    repo.unavailable = true;
    final unavailable = VisitRequestsViewModel(repo);
    await unavailable.load();
    expect(unavailable.unavailable, isTrue);
    unavailable.dispose();
    await repo.events.close();
  });
  testWidgets('Productor acepta con confirmación y comprador no autoacepta', (
    tester,
  ) async {
    final repo = Repo();
    await tester.pumpWidget(
      MaterialApp(home: VisitRequestsView(repository: repo, showTiles: false)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aceptar'), findsOneWidget);
    await tester.tap(find.text('Aceptar'));
    await tester.pumpAndSettle();
    expect(repo.operations, 0);
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(repo.operations, 1);
    expect(find.text('Aceptada'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await repo.events.close();
    final buyer = Repo()..actor = 'buyer';
    await tester.pumpWidget(
      MaterialApp(home: VisitRequestsView(repository: buyer, showTiles: false)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aceptar'), findsNothing);
    await tester.tap(find.byTooltip('Opciones de visita Tienda de prueba'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelar solicitud'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await buyer.events.close();
  });
}
