import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/shared_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/visit_request.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/visit_requests_repository.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_schedule_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/visit_request_form.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/visit_requests_view.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/visit_request_message.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'public_producer_profile_test.dart' show journey, producer;
import 'visit_requests_test.dart' show Repo, row;

class _LateName extends Repo {
  final pendingName = Completer<String?>();
  @override
  Future<String?> publicBuyerName() => pendingName.future;
}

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

void main() {
  SharedJourney published() => SharedJourney(journey('publico', producer));
  Future<void> open(WidgetTester tester, Repo repo, {double scale = 1}) async {
    addTearDown(repo.events.close);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: VisitRequestForm(
          journey: published(),
          repository: repo,
          showTiles: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final messageField = find.byKey(const Key('visit-request-message'));
  Future<void> editMessage(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text('Mensaje para el productor'));
    await tester.tap(find.text('Mensaje para el productor'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(messageField);
    await tester.enterText(messageField, text);
    await tester.pumpAndSettle();
  }

  Future<void> prepareLocation(WidgetTester tester) async {
    tester.widget<FlutterMap>(find.byType(FlutterMap)).options.onTap!(
      const TapPosition(Offset.zero, Offset.zero),
      const LatLng(-1.7, -78.6),
    );
    final locationName = find.widgetWithText(
      TextFormField,
      'Nombre del lugar comercial',
    );
    await tester.ensureVisible(locationName);
    await tester.enterText(locationName, 'Mi tienda');
    await tester.pumpAndSettle();
  }

  test(
    'borrador usa solo datos compartidos sin nombres ni fechas inventadas',
    () {
      final data = journey('publico', producer);
      final generic = visitRequestMessage(SharedJourney(data));
      expect(generic, contains('Punto publicado'));
      expect(generic, isNot(contains('soy')));
      expect(generic, isNot(contains('2026')));
      final point = (data['puntos'] as List).first as Map;
      point['horario'] = '2030-01-05T13:00:00Z';
      final named = visitRequestMessage(SharedJourney(data), buyerName: 'Ana');
      expect(named, contains('soy Ana'));
      expect(named, contains('2030-01-05 · 08:00'));
      expect(named, isNot(contains('GPS')));
      point['estado'] = 'completada';
      expect(
        visitRequestMessage(SharedJourney(data)),
        isNot(contains('Punto publicado')),
      );
    },
  );

  testWidgets('nombre tardío no sobrescribe un mensaje editado ni envía nada', (
    tester,
  ) async {
    final repo = _LateName();
    await open(tester, repo);
    await editMessage(tester, 'Mi mensaje revisado');
    repo.pendingName.complete('Nombre autorizado');
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextFormField>(messageField).controller!.text,
      'Mi mensaje revisado',
    );
    expect(repo.operations, 0);
  });

  for (final supported in [false, true]) {
    testWidgets(
      'revisión y confirmación única; adjunto disponible=$supported',
      (tester) async {
        final repo = Repo()
          ..actor = 'buyer'
          ..messageSupported = supported;
        if (!supported) {
          tester.view.physicalSize = const Size(320, 740);
          tester.view.devicePixelRatio = 1;
          tester.view.viewInsets = const FakeViewPadding(bottom: 200);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetViewInsets);
        }
        await open(tester, repo, scale: supported ? 1 : 1.6);
        await prepareLocation(tester);
        await editMessage(tester, 'Hola, quisiera coordinar mi visita.');
        await tester.tap(find.text('Enviar solicitud'));
        await tester.pumpAndSettle();
        expect(repo.operations, 0);
        expect(find.text('Hola, quisiera coordinar mi visita.'), findsWidgets);
        expect(
          find.textContaining(
            supported ? 'este mensaje adjunto' : 'El mensaje no se enviará',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Seguir editando'));
        await tester.pumpAndSettle();
        expect(repo.operations, 0);
        expect(
          tester.widget<TextFormField>(messageField).controller!.text,
          'Hola, quisiera coordinar mi visita.',
        );
        await tester.tap(find.text('Enviar solicitud'));
        await tester.pumpAndSettle();
        final confirm = tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Confirmar solicitud'),
            )
            .onPressed!;
        confirm();
        confirm();
        await tester.pumpAndSettle();
        expect(repo.operations, 1);
        expect(
          repo.created!['message'],
          supported ? 'Hola, quisiera coordinar mi visita.' : null,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('productor consulta mensaje adjunto en la solicitud existente', (
    tester,
  ) async {
    final repo = Repo()
      ..records = [
        VisitRequest.fromMap({...row(), 'mensaje': 'Mensaje privado revisado'}),
      ];
    addTearDown(repo.events.close);
    await tester.pumpWidget(
      MaterialApp(home: VisitRequestsView(repository: repo, showTiles: false)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mensaje del comprador'));
    await tester.pumpAndSettle();
    expect(find.text('Mensaje privado revisado'), findsOneWidget);
    expect(find.text('Aceptar'), findsOneWidget);
    expect(find.text('Rechazar'), findsOneWidget);
    expect(repo.operations, 0);
  });

  testWidgets(
    'cambiar de cuenta durante la confirmación impide enviar datos del borrador anterior',
    (tester) async {
      final repo = Repo()..actor = 'buyer';
      await open(tester, repo);
      await prepareLocation(tester);
      await tester.tap(find.text('Enviar solicitud'));
      await tester.pumpAndSettle();
      repo.actor = 'other-buyer';
      await tester.tap(find.text('Confirmar solicitud'));
      await tester.pumpAndSettle();
      expect(repo.operations, 0);
      expect(find.textContaining('La sesión cambió'), findsOneWidget);
    },
  );

  test(
    'capacidad nueva adjunta el mensaje en la misma operación estructurada',
    () async {
      final payloads = <Map<String, dynamic>>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'anon',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          final capability = request.url.path.endsWith('rec06_capacidades');
          if (!capability) {
            payloads.add(jsonDecode(request.body) as Map<String, dynamic>);
          }
          return http.Response(
            capability
                ? '{"mensaje":true}'
                : '{"solicitud":{},"evento_id":null}',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = VisitRequestsRepository(service: _Service(client));
      expect(await repo.supportsVisitMessage(), isTrue);
      await repo.create(
        id: 'same-id',
        sharedId: 'publico',
        name: 'Tienda',
        latitude: -1.7,
        longitude: -78.6,
        time: DateTime.utc(2030),
        minutes: 15,
        message: 'Mensaje revisado',
      );
      expect(payloads.single['p_id'], 'same-id');
      expect(payloads.single['p_mensaje'], 'Mensaje revisado');
      expect(payloads.single['p_nombre'], 'Tienda');
    },
  );

  test(
    'RPC nueva no hace reintentos degradados a otra solicitud si falla',
    () async {
      final calls = <String>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'anon',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          calls.add(request.url.path.split('/').last);
          return http.Response(
            '{"code":"PGRST202","message":"missing function"}',
            404,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = VisitRequestsRepository(service: _Service(client));
      expect(await repo.supportsVisitMessage(), isFalse);
      await expectLater(
        repo.create(
          id: 'same-id',
          sharedId: 'publico',
          name: 'Tienda',
          latitude: -1.7,
          longitude: -78.6,
          time: DateTime.utc(2030),
          minutes: 15,
          message: 'Mensaje revisado',
        ),
        throwsA(isA<SchedulingUnavailable>()),
      );
      expect(calls, ['rec06_capacidades', 'rec06_crear_con_mensaje']);
    },
  );
}
