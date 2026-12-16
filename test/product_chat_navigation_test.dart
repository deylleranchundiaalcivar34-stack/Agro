import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/chat/data/models/contact_request.dart';
import 'package:proyecto_agro/features/chat/data/repositories/contact_requests_repository.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/contact_producer_button.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// La solicitud guarda el producto y la cantidad sin abrir el chat directamente.
class _Requests extends ContactRequestsRepository {
  _Requests() : super(supabaseService: SupabaseService());
  String? productId;
  double? quantity;
  ContactRequest? current;
  bool failRead = false;
  bool duplicateOnSend = false;
  int reads = 0;
  final events = StreamController<void>.broadcast();

  @override
  String get currentUserId => 'buyer';

  @override
  Stream<void> changes(String account) => events.stream;

  @override
  Future<ContactRequest?> readProductContact({
    required String account,
    required String productId,
  }) async {
    expect(productId, 'product-1');
    reads++;
    if (failRead) throw const PostgrestException(message: 'Sin conexión');
    final request = current;
    return request != null && (request.isPending || request.isAccepted)
        ? request
        : null;
  }

  @override
  Future<ContactRequest> create({
    required String productId,
    required double quantity,
    required String initialMessage,
  }) async {
    this.productId = productId;
    this.quantity = quantity;
    current = _request('pendiente');
    if (duplicateOnSend) {
      throw const PostgrestException(message: 'Duplicada', code: '23505');
    }
    return current!;
  }

  @override
  Future<ContactRequest> createWithRetry({
    required String productId,
    required double quantity,
    required String initialMessage,
  }) => create(
    productId: productId,
    quantity: quantity,
    initialMessage: initialMessage,
  );
}

ContactRequest _request(String state) => ContactRequest(
  id: 'consulta-moras',
  productId: 'product-1',
  buyerId: 'buyer',
  productName: 'Moras',
  buyerName: 'Buyer',
  productUnit: null,
  quantity: 3,
  initialMessage: 'Consulta por moras',
  status: state,
  createdAt: null,
  chatId: 'pareja',
  isUnified: true,
);

const product = AgriculturalProduct(
  id: 'product-1',
  producerId: 'producer-1',
  categoryId: 1,
  phaseId: 1,
  name: 'Moras',
  availableQuantity: 50,
  unitPrice: 2,
  isPublished: true,
  categoryName: 'Frutas',
  phaseName: 'Preventa',
);

Widget _button(
  _Requests repository, {
  AgriculturalProduct? item = product,
  String account = 'buyer',
}) => ContactProducerButton(
  account: account,
  productId: 'product-1',
  product: item,
  repository: repository,
);

Future<void> _mount(WidgetTester tester, _Requests repository) async {
  addTearDown(repository.events.close);
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: _button(repository))),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('la consulta se envia antes de abrir un chat', (tester) async {
    final repository = _Requests();
    await _mount(tester, repository);
    await tester.tap(find.text('Consultar al productor'));
    await tester.pumpAndSettle();
    expect(repository.productId, isNull);
    await tester.enterText(find.byType(TextFormField).first, '3');
    await tester.ensureVisible(find.text('Enviar consulta'));
    await tester.tap(find.text('Enviar consulta'));
    await tester.pumpAndSettle();
    expect(repository.productId, 'product-1');
    expect(repository.quantity, 3);
    expect(find.text('Consulta enviada · Esperando respuesta'), findsOneWidget);
    expect(find.text('Consultar al productor'), findsNothing);
  });

  testWidgets('revalida el estado al pulsar y tras rechazo o cancelación', (
    tester,
  ) async {
    final repository = _Requests();
    await _mount(tester, repository);
    repository.current = _request('pendiente');
    await tester.tap(find.text('Consultar al productor'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Consulta enviada · Esperando respuesta'), findsOneWidget);

    // El repositorio solo devuelve solicitudes pendientes o aceptadas.
    for (final state in ['rechazada', 'cancelada']) {
      repository.current = _request(state);
      repository.events.add(null);
      await tester.pumpAndSettle();
      expect(
        find.text('Consultar al productor'),
        findsOneWidget,
        reason: state,
      );
      repository.current = _request('pendiente');
      repository.events.add(null);
      await tester.pumpAndSettle();
      expect(find.text('Consultar al productor'), findsNothing);
    }
    expect(repository.productId, isNull);
  });

  testWidgets(
    'la aceptación abre la solicitud exacta de una conversación compartida',
    (tester) async {
      final repository = _Requests()..current = _request('pendiente');
      addTearDown(repository.events.close);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(body: _button(repository, item: null)),
          ),
          GoRoute(
            path: '/chat/:room',
            builder: (_, state) => Scaffold(
              body: Text(
                '${state.pathParameters['room']} · ${state.uri.queryParameters['solicitud']}',
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      expect(
        find.text('Consulta enviada · Esperando respuesta'),
        findsOneWidget,
      );
      repository.current = _request('aceptada');
      repository.events.add(null);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abrir conversación'));
      await tester.pumpAndSettle();
      expect(find.text('pareja · consulta-moras'), findsOneWidget);
    },
  );

  testWidgets(
    'una lectura fallida exige verificar antes de ofrecer el formulario',
    (tester) async {
      final repository = _Requests()..failRead = true;
      await _mount(tester, repository);
      expect(find.text('Consultar al productor'), findsNothing);
      repository.failRead = false;
      await tester.tap(
        find.text('No se pudo verificar la consulta. Reintentar'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Consultar al productor'), findsOneWidget);
    },
  );

  testWidgets(
    'un envío concurrente cierra el formulario y muestra el pendiente',
    (tester) async {
      final repository = _Requests()..duplicateOnSend = true;
      await _mount(tester, repository);
      await tester.tap(find.text('Consultar al productor'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '3');
      await tester.ensureVisible(find.text('Enviar consulta'));
      await tester.tap(find.text('Enviar consulta'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNothing);
      expect(
        find.text('Consulta enviada · Esperando respuesta'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'oculta nuevas consultas sin stock, fuera de ventas o del titular',
    (tester) async {
      final repository = _Requests();
      addTearDown(repository.events.close);
      for (final item in [
        product.withQuantity(0),
        product.withVisibility(false),
        product.withOrganic(phaseId: 4).withVisibility(true),
        null,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: _button(repository, item: item)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Consultar al productor'), findsNothing);
      }
      final reads = repository.reads;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: _button(repository, account: product.producerId),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(repository.reads, reads);
      expect(find.text('Consultar al productor'), findsNothing);
    },
  );
}
