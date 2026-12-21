import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proyecto_agro/core/router/app_router.dart';
import 'package:proyecto_agro/core/router/navigation.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Service extends SupabaseService {
  @override
  User? get currentUser => null;
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
}

class _Shell extends StatelessWidget {
  const _Shell(this.child);
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(body: child);
}

void main() {
  late AuthViewModel auth;
  late AppRouter app;
  setUp(() async {
    final service = _Service();
    auth = AuthViewModel(
      supabaseService: service,
      profileRepository: ProfileRepository(supabaseService: service),
    );
    await auth.initialLoad;
    app = AppRouter(authViewModel: auth, initialLocation: '/products');
  });
  tearDown(() {
    app.router.dispose();
    auth.dispose();
  });
  test('crear, detalle, editar y conversación comparten el navegador raíz', () {
    final shell = app.router.configuration.routes
        .whereType<StatefulShellRoute>()
        .single;
    final catalog = shell.branches
        .expand((branch) => branch.routes)
        .whereType<GoRoute>()
        .singleWhere((route) => route.path == '/products');
    final detail = catalog.routes.whereType<GoRoute>().singleWhere(
      (route) => route.path == ':id',
    );
    final create = catalog.routes.whereType<GoRoute>().singleWhere(
      (route) => route.path == 'create',
    );
    final edit = detail.routes.whereType<GoRoute>().single;
    final chat = shell.branches
        .expand((branch) => branch.routes)
        .whereType<GoRoute>()
        .singleWhere((route) => route.path == '/chat')
        .routes
        .whereType<GoRoute>()
        .singleWhere((route) => route.path == ':roomId');
    final root = app.router.routerDelegate.navigatorKey;
    for (final route in [create, detail, edit, chat]) {
      expect(route.parentNavigatorKey, same(root));
    }
  });
  for (final secondProduct in ['a', 'b']) {
    testWidgets(
      'catálogo → detalle → perfil → producto $secondProduct no monta otro shell',
      (tester) async {
        final shell = app.router.configuration.routes
            .whereType<StatefulShellRoute>()
            .single;
        final catalog = shell.branches
            .expand((b) => b.routes)
            .whereType<GoRoute>()
            .firstWhere((r) => r.path == '/products');
        final detail = catalog.routes.whereType<GoRoute>().firstWhere(
          (r) => r.path == ':id',
        );
        final chat = shell.branches
            .expand((branch) => branch.routes)
            .whereType<GoRoute>()
            .singleWhere((route) => route.path == '/chat')
            .routes
            .whereType<GoRoute>()
            .singleWhere((route) => route.path == ':roomId');
        final root = GlobalKey<NavigatorState>();
        CustomTransitionPage<void> page(GoRouterState state, Widget child) =>
            CustomTransitionPage(
              key: state.pageKey,
              child: child,
              transitionDuration: const Duration(milliseconds: 240),
              reverseTransitionDuration: const Duration(milliseconds: 240),
              transitionsBuilder: (context, a, s, child) =>
                  agroPageTransition(context, a, child),
            );
        final router = GoRouter(
          navigatorKey: root,
          initialLocation: '/products',
          routes: [
            StatefulShellRoute.indexedStack(
              builder: (_, _, nav) => _Shell(nav),
              branches: [
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: '/products',
                      builder: (_, _) => const Scaffold(body: Text('Catálogo')),
                      routes: [
                        GoRoute(
                          path: ':id',
                          parentNavigatorKey: detail.parentNavigatorKey == null
                              ? null
                              : root,
                          pageBuilder: (_, s) => page(
                            s,
                            Scaffold(
                              appBar: AppBar(
                                title: Text(
                                  'Detalle ${s.pathParameters['id']}',
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: '/chat',
                      builder: (_, _) => const Scaffold(body: Text('Mensajes')),
                      routes: [
                        GoRoute(
                          path: ':roomId',
                          parentNavigatorKey: chat.parentNavigatorKey == null
                              ? null
                              : root,
                          pageBuilder: (_, s) => page(
                            s,
                            Scaffold(
                              appBar: AppBar(title: const Text('Conversación')),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            GoRoute(
              path: '/producer/:id',
              pageBuilder: (_, s) => page(
                s,
                Scaffold(appBar: AppBar(title: const Text('Perfil'))),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();
        final shellElement = tester.element(find.byType(_Shell));
        for (final path in [
          '/products/a',
          '/producer/p',
          '/products/$secondProduct',
        ]) {
          router.push(path);
          await tester.pumpAndSettle();
          expect(find.byType(AppBar), findsOneWidget);
        }
        expect(find.byType(_Shell, skipOffstage: false), findsOneWidget);
        expect(
          tester.element(find.byType(_Shell, skipOffstage: false)),
          same(shellElement),
        );
        router.push('/chat/c');
        await tester.pumpAndSettle();
        expect(find.byType(_Shell, skipOffstage: false), findsOneWidget);
        expect(find.byType(AppBar), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('Detalle $secondProduct'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Perfil'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Detalle a'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('Catálogo'), findsOneWidget);
      },
    );
  }
  testWidgets('el fade intermedio no mezcla el fondo de la página anterior', (
    tester,
  ) async {
    final boundary = GlobalKey();
    late BuildContext origin;
    // Capturar todo el Navigator, incluyendo la ruta nueva.
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          theme: ThemeData(scaffoldBackgroundColor: Colors.white),
          home: Builder(
            builder: (context) {
              origin = context;
              return const Scaffold(backgroundColor: Colors.red);
            },
          ),
        ),
      ),
    );
    Navigator.of(origin).push(
      AgroPageRoute<void>(
        builder: (_) => const Scaffold(backgroundColor: Colors.white),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final render =
        boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    Future<int?> green() => tester.runAsync(() async {
      final image = await render.toImage(pixelRatio: 1);
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final offset = ((image.height ~/ 2) * image.width + image.width ~/ 2) * 4;
      final value = bytes.getUint8(offset + 1);
      image.dispose();
      return value;
    });
    expect(
      await green(),
      255,
      reason: 'El rojo anterior no debe transparentarse',
    );
    await tester.pumpAndSettle();
    Navigator.of(origin).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      await green(),
      255,
      reason: 'Regresar tampoco debe mezclar superficies',
    );
    await tester.pumpAndSettle();
    expect(
      await green(),
      closeTo(Colors.red.g * 255, .5),
      reason: 'La página anterior reaparece al terminar el regreso',
    );
  });
}
