import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/router/navigation.dart';
import 'package:proyecto_agro/features/assistant/data/assistant_reply.dart';
import 'package:proyecto_agro/features/assistant/data/assistant_service.dart';
import 'package:proyecto_agro/features/assistant/presentation/assistant_view.dart';
import 'package:proyecto_agro/features/assistant/presentation/assistant_result_cards.dart';
import 'package:proyecto_agro/features/products/data/models/product_result_filter.dart';

import 'assistant_voice_test.dart' show FakeAudio;

const owner = '00000000-0000-0000-0000-000000000001';
const productId = '00000000-0000-0000-0000-000000000002';
const producerId = '00000000-0000-0000-0000-000000000003';
Map<String, dynamic> card({
  bool published = true,
  String producer = producerId,
}) => {
  'id': productId,
  'producerId': producer,
  'published': published,
  'name': 'Aguacate local',
  'distanceKm': 1.1,
  'price': 2.75,
  'unit': 'kg',
  'category': 'Frutas',
  'phase': 'Venta directa',
  'producer': {'id': producer, 'name': 'Finca pública', 'place': 'Manabí'},
  'url': 'https://destino-inventado.example',
};
Map<String, dynamic> response({bool own = false, List<Object?>? rows}) => {
  'answer': 'Estas son las publicaciones encontradas.',
  'navigation': {
    'own': own,
    'products': rows ?? [card()],
    'url': '/admin',
  },
};

void main() {
  test('accesos a apartados usan lista cerrada y restringen recorridos y ventas al productor', () async {
    final reply = AssistantReply.fromMap(
      {
        'answer': 'Resumen',
        'navigation': {
          'sections': ['orders', 'visits', 'journeys', 'inventory', '/admin'],
        },
      },
      owner: owner,
      role: 'buyer',
    );
    expect(reply.sections, ['orders', 'visits']);
    final service = AssistantService(
      account: () => owner,
      navigationRead: (_, _) async =>
          throw StateError('No debe consultar datos para un apartado'),
    );
    expect(
      await service.destination(
        const AssistantTarget.section('orders'),
        owner: owner,
        role: 'buyer',
      ),
      '/profile/orders',
    );
    await expectLater(
      service.destination(
        const AssistantTarget.section('journeys'),
        owner: owner,
        role: 'buyer',
      ),
      throwsStateError,
    );
    await expectLater(
      service.destination(
        const AssistantTarget.section('/admin'),
        owner: owner,
        role: 'producer',
      ),
      throwsStateError,
    );
    expect(
      await service.destination(
        const AssistantTarget.section('journeys'),
        owner: owner,
        role: 'producer',
      ),
      '/profile/recorridos',
    );
  });
  test('parsea datos reales y descarta URLs, IDs inválidos y registros privados ajenos', () {
    final reply = AssistantReply.fromMap(
      response(
        rows: [
          card(),
          {...card(), 'id': 'https://malicioso'},
          card(published: false),
        ],
      ),
      owner: owner,
      role: 'buyer',
    );
    expect(reply.products, hasLength(1));
    expect(reply.products.single.name, 'Aguacate local');
    expect(reply.products.single.price, 2.75);
    expect(
      reply.products.single.productTarget.location([productId]),
      '/products/$productId',
    );
    final hidden = AssistantReply.fromMap(
      response(own: true, rows: [card(published: false, producer: owner)]),
      owner: owner,
      role: 'producer',
    );
    expect(hidden.products, hasLength(1));
    expect(
      AssistantReply.fromMap(
        response(own: true),
        owner: owner,
        role: 'buyer',
      ).products,
      isEmpty,
    );
    expect(
      AssistantReply.fromMap(
        {'answer': 'Texto sin enlaces ni tarjetas'},
        owner: owner,
        role: 'buyer',
      ).products,
      isEmpty,
    );
    expect(ProductResultFilter.parse('https://malicioso'), isEmpty);
    expect(
      ProductResultFilter.parse(List.filled(9, productId).join(',')),
      isEmpty,
    );
    expect(ProductResultFilter.parse('$productId,$producerId'), [
      productId,
      producerId,
    ]);
  });

  test(
    'revalida publicaciones retiradas y perfiles revocados antes de navegar',
    () async {
      var published = false;
      var publicProfile = false;
      final service = AssistantService(
        account: () => owner,
        navigationRead: (kind, ids) async =>
            kind == AssistantTargetKind.producer
            ? publicProfile
                  ? [
                      {'id_productor': producerId},
                    ]
                  : []
            : [
                {
                  'id_producto': productId,
                  'id_productor': producerId,
                  'estado_publicacion': published,
                },
              ],
      );
      await expectLater(
        service.destination(
          const AssistantTarget.product(productId),
          owner: owner,
          role: 'buyer',
        ),
        throwsStateError,
      );
      published = true;
      expect(
        await service.destination(
          const AssistantTarget.product(productId),
          owner: owner,
          role: 'buyer',
        ),
        '/products/$productId',
      );
      await expectLater(
        service.destination(
          const AssistantTarget.producer(producerId),
          owner: owner,
          role: 'buyer',
        ),
        throwsStateError,
      );
      publicProfile = true;
      expect(
        await service.destination(
          const AssistantTarget.producer(producerId),
          owner: owner,
          role: 'buyer',
        ),
        '/producer/$producerId',
      );
    },
  );

  test('catálogo conserva solo resultados aún autorizados y detecta cambios de sesión', () async {
    var current = owner;
    final pending = Completer<List<Map<String, dynamic>>>();
    final service = AssistantService(
      account: () => current,
      navigationRead: (_, _) => pending.future,
    );
    final access = service.destination(
      const AssistantTarget.catalogue([productId]),
      owner: owner,
      role: 'buyer',
    );
    current = producerId;
    pending.complete([
      {'id_producto': productId, 'estado_publicacion': true},
    ]);
    await expectLater(access, throwsStateError);
    final filtered = AssistantService(
      account: () => owner,
      navigationRead: (_, _) async => [
        {'id_producto': productId, 'estado_publicacion': true},
        {'id_producto': producerId, 'estado_publicacion': false},
      ],
    );
    final route = Uri.parse(
      await filtered.destination(
        const AssistantTarget.catalogue([productId, producerId]),
        owner: owner,
        role: 'buyer',
      ),
    );
    expect(route.path, '/products');
    expect(route.queryParameters['results'], productId);
    await expectLater(
      filtered.destination(
        const AssistantTarget.product('/admin'),
        owner: owner,
        role: 'buyer',
      ),
      throwsStateError,
    );
    await expectLater(
      filtered.destination(
        const AssistantTarget.catalogue([productId], own: true),
        owner: owner,
        role: 'buyer',
      ),
      throwsStateError,
    );
  });

  testWidgets(
    'tarjetas compactas legibles en móvil pequeño con texto ampliado',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final reply = AssistantReply.fromMap(
        response(
          rows: [
            card(),
            {
              ...card(),
              'id': producerId,
              'name': 'Nombre público de producto bastante largo y legible',
            },
            {
              ...card(),
              'id': owner,
              'producerId': productId,
              'producer': null,
              'name': 'Producto sin perfil público',
            },
          ],
        ),
        owner: owner,
        role: 'buyer',
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.6)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: AssistantResultCards(reply: reply, onOpen: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Aguacate local'), findsOneWidget);
      expect(find.text('Finca pública'), findsOneWidget);
      expect(find.text('Ver productor'), findsOneWidget);
      expect(find.text('Ver producto'), findsNWidgets(3));
      expect(find.text('Producto sin perfil público'), findsOneWidget);
      expect(find.textContaining('Aprox. 1,1 km'), findsWidgets);
      expect(find.textContaining(productId), findsNothing);
      expect(find.textContaining('https://'), findsNothing);
    },
  );

  testWidgets(
    'abre producto, perfil y catálogo con un solo acceso ante doble pulsación',
    (tester) async {
      final gate = Completer<List<Map<String, dynamic>>>();
      var reads = 0;
      final service = AssistantService(
        account: () => owner,
        transport: (_) async => response(),
        navigationRead: (kind, ids) async {
          reads++;
          if (reads == 1) return gate.future;
          return kind == AssistantTargetKind.producer
              ? [
                  {'id_productor': producerId},
                ]
              : [
                  {
                    'id_producto': productId,
                    'id_productor': producerId,
                    'estado_publicacion': true,
                  },
                ];
        },
      );
      final router = GoRouter(
        routes: [
          ShellRoute(
            builder: (_, _, child) => Scaffold(
              appBar: AppBar(title: const Text('Inicio AGRO+')),
              bottomNavigationBar: const Text('Navegación principal'),
              body: child,
            ),
            routes: [
              GoRoute(
                path: '/',
                builder: (context, _) => TextButton(
                  onPressed: () => context.pushOnce(AppRoutes.assistant),
                  child: const Text('Abrir asistente'),
                ),
              ),
            ],
          ),
          GoRoute(
            path: AppRoutes.assistant,
            builder: (_, _) => AssistantConversation(
              owner: owner,
              role: 'buyer',
              service: service,
              audio: FakeAudio(),
            ),
          ),
          GoRoute(
            path: '/products/:id',
            builder: (_, _) => const Scaffold(body: Text('Detalle validado')),
          ),
          GoRoute(
            path: '/producer/:id',
            builder: (_, _) => const Scaffold(body: Text('Perfil validado')),
          ),
          GoRoute(
            path: '/products',
            builder: (_, state) => Scaffold(
              body: Text('Resultados ${state.uri.queryParameters['results']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.tap(find.text('Abrir asistente'));
      await tester.tap(find.text('Abrir asistente'));
      await tester.pumpAndSettle();
      expect(find.byType(AssistantConversation), findsOneWidget);
      expect(find.text('Inicio AGRO+'), findsNothing);
      expect(find.text('Navegación principal'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Busco aguacate');
      await tester.tap(find.byTooltip('Enviar consulta'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ver producto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver producto'));
      await tester.tap(find.text('Ver producto'));
      await tester.pump();
      expect(reads, 1);
      gate.complete([
        {
          'id_producto': productId,
          'id_productor': producerId,
          'estado_publicacion': true,
        },
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Detalle validado'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ver productor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver productor'));
      await tester.pumpAndSettle();
      expect(find.text('Perfil validado'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ver este producto en el catálogo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver este producto en el catálogo'));
      await tester.pumpAndSettle();
      expect(find.text('Resultados $productId'), findsOneWidget);
      expect(reads, 3);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(AssistantConversation), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Abrir asistente'), findsOneWidget);
      expect(find.byType(AssistantConversation), findsNothing);
    },
  );
}
