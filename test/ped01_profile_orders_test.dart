import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/router/app_router.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/chat/data/models/unified_chat.dart';
import 'package:proyecto_agro/features/chat/data/repositories/chat_orders_repository.dart';
import 'package:proyecto_agro/features/profile/data/models/order_overview.dart';
import 'package:proyecto_agro/features/profile/data/models/profile_order.dart';
import 'package:proyecto_agro/features/profile/data/repositories/profile_orders_repository.dart';
import 'package:proyecto_agro/features/profile/presentation/views/canonical_profile_orders_view.dart';
import 'package:proyecto_agro/features/profile/presentation/views/profile_orders_view.dart';

OrderOverview _order(
  String id,
  String name, {
  bool legacy = false,
  String state = 'confirmado',
  String agreement = 'acuerdo',
  String room = 'sala',
}) => OrderOverview.fromMap({
  'id': id,
  'comprador': 'comprador',
  'productor': 'productor',
  'negociacion': legacy ? null : agreement,
  'conversacion': legacy ? null : room,
  'origen': legacy ? null : 'negociada',
  'fecha': legacy ? null : '2026-12-09T17:45:00Z',
  'moneda': legacy ? null : 'USD',
  'total': 6.25,
  'estado': state,
  'lineas': [
    {
      'nombre': name,
      'cantidad': 2,
      'unidad': legacy ? null : 'kg',
      'precio': 3.125,
    },
  ],
});

class _ListRepo extends Fake implements ProfileOrdersRepository {
  final events = StreamController<void>.broadcast();
  final calls = <(bool, String, String, String?)>[];
  var state = 'confirmado';
  var oldCalls = 0;
  var fail = false;
  List<OrderOverview>? salesOrders;
  Completer<void>? waiting;

  @override
  Stream<void> changes(String account) => events.stream;

  @override
  Future<List<ProfileOrder>> listMine() async {
    oldCalls++;
    return const [];
  }

  @override
  Future<OrdersOverviewPage> readPage(
    String account, {
    required bool sales,
    required String state,
    required String search,
    OrderOverview? before,
  }) async {
    calls.add((sales, state, search, before?.id));
    await waiting?.future;
    if (fail) throw StateError('Fallo de conexión');
    const counts = {
      'todos': 31,
      'activos': 13,
      'entregados': 8,
      'incidencias': 7,
      'cancelados': 3,
    };
    final rows = switch ((sales, search, before)) {
      (_, 'sin resultados', _) => <OrderOverview>[],
      (true, _, null) =>
        salesOrders ??
            [_order('venta-1', 'Mango histórico', state: this.state)],
      (false, _, null) => [_order('compra-1', 'Cacao histórico')],
      (_, _, _) => [
        _order('historico-2', 'Arroz', legacy: true, state: 'Pendiente'),
      ],
    };
    return OrdersOverviewPage(
      rows,
      counts,
      const {},
      before == null && rows.isNotEmpty,
    );
  }
}

class _CycleRepo extends Fake implements ChatOrdersRepository {
  final events = StreamController<Map<String, dynamic>>.broadcast();
  final writes = <(String, Map<String, Object?>)>[];
  final wait = Completer<void>();
  String state = 'confirmado';
  String orderId = 'venta-1';
  List<String>? actions;
  bool pendingAttempt = false;
  bool denyRead = false;
  int recoveries = 0;

  Map<String, dynamic> get row => {
    'id_pedido': orderId,
    'estado': state,
    'revision': state == 'confirmado' ? 0 : 1,
    'etapa': state,
    'acciones':
        actions ?? (state == 'confirmado' ? ['preparar'] : ['despachar']),
    'nombre': 'Mango histórico',
    'cantidad': 2,
    'unidad': 'kg',
    'precio': 3.125,
    'total': 6.25,
    'moneda': 'USD',
    'comprometido': 2,
    'recuperado': 0,
    'entregado': 0,
    'perdido': 0,
    'eventos': [],
  };

  @override
  Stream<Map<String, dynamic>> watch(String account, String deal) =>
      events.stream;
  @override
  Future<Map<String, dynamic>> read(String account, String deal) async {
    if (denyRead) {
      throw const PostgrestException(code: '42501', message: 'Denegado');
    }
    return row;
  }

  @override
  Future<Map<String, dynamic>?> pending(String account, String deal) async =>
      pendingAttempt ? {'rpc': 'agro_operar_pedido'} : null;
  @override
  Future<Map<String, dynamic>?> recover(String account, String deal) async {
    expect(deal, 'acuerdo');
    recoveries++;
    return null;
  }

  @override
  Future<Map<String, dynamic>?> submit(
    String account,
    String deal,
    String rpc,
    Map<String, Object?> arguments,
  ) async {
    expect(deal, 'acuerdo');
    writes.add((rpc, arguments));
    await wait.future;
    return {'id_pedido': 'venta-1'};
  }
}

class _Auth extends ChangeNotifier implements AuthViewModel {
  @override
  UserRole get selectedRole => UserRole.producer;
  @override
  bool get isVerifiedAdministrator => false;
  @override
  User get currentUser => User(
    id: 'productor',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '',
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _screen(_ListRepo repo, {bool sales = true, _CycleRepo? cycle}) =>
    CanonicalProfileOrdersView(
      account: sales ? 'productor' : 'comprador',
      canSell: sales,
      repository: repo,
      ordersRepository: cycle,
    );

void main() {
  testWidgets('abre pedidos con el shell debajo de Mis pedidos', (
    tester,
  ) async {
    final repo = _ListRepo()
      ..salesOrders = [
        _order('venta-1', 'Lechuga'),
        _order('venta-2', 'Tomate', agreement: 'acuerdo-2'),
        _order('venta-3', 'Cebolla', agreement: 'acuerdo-3', room: 'otra-sala'),
      ];
    addTearDown(repo.events.close);
    Widget chat(BuildContext context, GoRouterState state) => Scaffold(
      appBar: AppBar(title: Text("Chat ${state.pathParameters['roomId']}")),
    );
    final auth = _Auth();
    final appRouter = AppRouter(
      authViewModel: auth,
      initialLocation: AppRoutes.home,
    ).router;
    addTearDown(auth.dispose);
    addTearDown(appRouter.dispose);
    final ordersChat = appRouter.configuration.routes
        .whereType<GoRoute>()
        .singleWhere((route) => route.path == AppRoutes.profileOrderChat);
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(path: '/profile/orders', builder: (_, _) => _screen(repo)),
        GoRoute(path: ordersChat.path, builder: chat),
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => shell,
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/home',
                  builder: (context, _) => Scaffold(
                    body: TextButton(
                      onPressed: () => context.push('/profile/orders'),
                      child: const Text('Entrar a Mis pedidos'),
                    ),
                  ),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/chat',
                  builder: (_, _) => const Scaffold(),
                  routes: [GoRoute(path: ':roomId', builder: chat)],
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('Entrar a Mis pedidos'));
    await tester.pumpAndSettle();

    // Dos acuerdos comparten una sala y el tercero usa otra conversación.
    for (final (name, room) in [
      ('Lechuga', 'sala'),
      ('Tomate', 'sala'),
      ('Cebolla', 'otra-sala'),
    ]) {
      final button = find.descendant(
        of: find.widgetWithText(Card, '$name · 2 kg'),
        matching: find.text('Abrir conversación'),
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Chat $room'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Mis pedidos'), findsOneWidget);
    }
  });

  testWidgets(
    'entrada de Mis pedidos conserva el lector histórico con el indicador apagado',
    (tester) async {
      final repo = _ListRepo();
      final auth = _Auth();
      addTearDown(auth.dispose);
      addTearDown(repo.events.close);
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthViewModel>.value(
          value: auth,
          child: MaterialApp(home: ProfileOrdersView(repository: repo)),
        ),
      );
      await tester.pumpAndSettle();
      if (ped01Enabled) {
        expect(repo.oldCalls, 0);
        expect(find.text('Mis ventas'), findsOneWidget);
      } else {
        expect(repo.oldCalls, 1);
        expect(repo.calls, isEmpty);
        expect(find.text('Mis ventas'), findsNothing);
      }
    },
  );

  testWidgets(
    'página pequeña muestra ambas secciones, contadores y filtros desplazables',
    (tester) async {
      final repo = _ListRepo();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 560);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(repo.events.close);
      await tester.pumpWidget(MaterialApp(home: _screen(repo)));
      await tester.pumpAndSettle();
      expect(find.text('31'), findsOneWidget);
      expect(find.text('Mango histórico · 2 kg'), findsOneWidget);
      for (final key in ['contadores-pedidos', 'filtros-pedidos']) {
        final row = find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(Scrollable),
        );
        final position = tester.state<ScrollableState>(row).position;
        expect(position.axis, Axis.horizontal);
        expect(position.maxScrollExtent, greaterThan(0));
      }
      final cancelados = find.widgetWithText(FilterChip, 'Cancelados');
      await tester.ensureVisible(cancelados);
      await tester.pumpAndSettle();
      await tester.tap(cancelados);
      await tester.pumpAndSettle();
      expect(repo.calls.last.$2, 'cancelados');
      await tester.ensureVisible(find.text('Mis compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mis compras'));
      await tester.pumpAndSettle();
      expect(repo.calls.last.$1, false);
      await tester.scrollUntilVisible(
        find.text('Cargar más'),
        160,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text('Cargar más'));
      await tester.pumpAndSettle();
      expect(repo.calls.last.$4, 'compra-1');
      await tester.scrollUntilVisible(
        find.text('Arroz · 2'),
        120,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Arroz · 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('búsqueda de comprador, carga, error y actualización manual', (
    tester,
  ) async {
    final repo = _ListRepo()..waiting = Completer<void>();
    addTearDown(repo.events.close);
    await tester.pumpWidget(MaterialApp(home: _screen(repo, sales: false)));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    repo.waiting!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Mis ventas'), findsNothing);
    await tester.enterText(find.byType(TextField), 'sin resultados');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(repo.calls.last.$3, 'sin resultados');
    expect(find.text('No hay pedidos para esta búsqueda.'), findsOneWidget);
    repo.fail = true;
    await tester.tap(find.byTooltip('Actualizar pedidos'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No pudimos cargar'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
  });

  // La tarjeta solo ofrece atajos proyectados para el actor de la sesión.
  testWidgets(
    'compras destaca recepción, espera y protege permisos revocados',
    (tester) async {
      final repo = _ListRepo();
      final cycle = _CycleRepo()
        ..orderId = 'compra-1'
        ..state = 'en_entrega'
        ..actions = ['solicitar_cancelacion', 'confirmar_recepcion'];
      addTearDown(repo.events.close);
      addTearDown(cycle.events.close);
      await tester.pumpWidget(
        MaterialApp(home: _screen(repo, sales: false, cycle: cycle)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Total acordado 6.25 USD'), findsOneWidget);
      expect(find.text('En entrega'), findsAtLeastNWidgets(1));
      expect(find.text('Confirmar recepción'), findsOneWidget);
      expect(find.text('Solicitar cancelación'), findsNothing);
      expect(find.text('Ver detalle'), findsOneWidget);
      expect(find.text('Abrir conversación'), findsOneWidget);

      await tester.tap(find.text('Confirmar recepción'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Volver'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      cycle.denyRead = true;
      await tester.tap(find.text('Confirmar recepción'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('no tiene autorización'), findsOneWidget);
      expect(cycle.writes, isEmpty);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Confirmar recepción'), findsNothing);
      cycle.denyRead = false;
      cycle.pendingAttempt = true;
      repo.events.add(null);
      await tester.pumpAndSettle();
      expect(
        find.text('Hay una operación pendiente de verificar.'),
        findsOneWidget,
      );
      expect(find.text('Confirmar recepción'), findsNothing);
    },
  );

  testWidgets(
    'detalle reusa la operación por acuerdo y abre el chat canónico',
    (tester) async {
      final repo = _ListRepo();
      final cycle = _CycleRepo();
      addTearDown(repo.events.close);
      addTearDown(cycle.events.close);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => _screen(repo, cycle: cycle),
          ),
          GoRoute(
            path: AppRoutes.profileOrderChat,
            builder: (context, state) => Scaffold(
              body: Center(
                child: Text("Chat ${state.pathParameters['roomId']}"),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver detalle'));
      await tester.pumpAndSettle();
      expect(find.text('Origen: negociación'), findsOneWidget);
      expect(cycle.recoveries, 1);
      await tester.tap(find.text('Preparar pedido'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar'));
      await tester.pump();
      expect(cycle.writes.single.$1, 'agro_operar_pedido');
      expect(cycle.writes.single.$2['p_revision'], 0);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Preparar pedido').last,
            )
            .onPressed,
        isNull,
      );
      cycle.state = 'en_preparacion';
      cycle.events.add(cycle.row);
      repo.state = cycle.state;
      repo.events.add(null);
      cycle.wait.complete();
      await tester.pumpAndSettle();
      expect(find.text('Pedido · En preparación'), findsOneWidget);
      await tester.tap(find.text('Abrir conversación'));
      await tester.pumpAndSettle();
      expect(find.text('Chat sala'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(cycle.recoveries, 2);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Card, 'En preparación'), findsOneWidget);
    },
  );
}
