import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/visit_request.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/producer_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/visit_requests_repository.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_schedule_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/visit_requests_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/visit_requests_view.dart';
import 'package:proyecto_agro/features/chat/utils/chat_notification_route.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';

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
  String actor = 'producer';
  final events = StreamController<void>.broadcast();
  int reads = 0, operations = 0;
  bool unavailable = false, fail = false;
  String? lastId;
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
    operations++;
    records = [VisitRequest.fromMap(row(state: 'aceptada'))];
  }
}

void main() {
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
      await Future<void>.delayed(Duration.zero);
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
    expect(find.text('Cancelar solicitud'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await buyer.events.close();
  });
}
