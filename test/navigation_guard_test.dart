import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proyecto_agro/core/router/navigation.dart';
import 'package:proyecto_agro/core/router/app_router.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Service extends SupabaseService {
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
  @override
  User? get currentUser => null;
}

void main() {
  test('Crear recorrido es una ruta directa sin montar Mis recorridos', () {
    final service = _Service();
    final auth = AuthViewModel(
      supabaseService: service,
      profileRepository: ProfileRepository(supabaseService: service),
    );
    final router = AppRouter(
      authViewModel: auth,
      initialLocation: AppRoutes.welcome,
    ).router;
    addTearDown(router.dispose);
    addTearDown(auth.dispose);
    final routes = router.configuration.routes.whereType<GoRoute>();
    expect(
      routes.singleWhere((r) => r.path == AppRoutes.assistant).pageBuilder,
      isNotNull,
    );
    final planner = routes.singleWhere(
      (r) => r.path == AppRoutes.journeyPlanner,
    );
    expect(planner.pageBuilder, isNotNull);
    expect(planner.redirect, isNull);
    expect(planner.routes, isEmpty);
    expect(
      routes
          .singleWhere((r) => r.path == AppRoutes.producerRoutes)
          .routes
          .whereType<GoRoute>()
          .where((r) => r.path == 'crear'),
      isEmpty,
    );
  });

  testWidgets(
    'pulsaciones repetidas abren una ruta y Atrás permite abrirla de nuevo',
    (tester) async {
      late BuildContext home;
      var builds = 0;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) {
              home = context;
              return const Scaffold(body: Text('Inicio de prueba'));
            },
          ),
          GoRoute(
            path: '/detalle',
            builder: (_, _) {
              builds++;
              return const Scaffold(body: Text('Detalle de prueba'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      final opened = home.pushOnce<int>('/detalle');
      final duplicate = home.pushOnce<int>('/detalle');
      await tester.pumpAndSettle();
      expect(await duplicate, isNull);
      expect(find.text('Detalle de prueba'), findsOneWidget);
      router.pop(7);
      await tester.pumpAndSettle();
      expect(await opened, 7);
      expect(find.text('Inicio de prueba'), findsOneWidget);
      final previousBuilds = builds;
      home.pushOnce<int>('/detalle');
      await tester.pumpAndSettle();
      expect(builds, greaterThan(previousBuilds));
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Inicio de prueba'), findsOneWidget);
    },
  );

  testWidgets(
    'pantallas imperativas evitan duplicados y respetan movimiento reducido',
    (tester) async {
      late BuildContext home;
      Duration? duration;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Builder(
            builder: (context) {
              home = context;
              return const Scaffold(body: Text('Origen'));
            },
          ),
        ),
      );
      Widget screen(BuildContext context) {
        duration = (ModalRoute.of(context) as PageRoute).transitionDuration;
        return const Scaffold(key: ValueKey('destino'), body: Text('Destino'));
      }

      // The same screen identity is reserved until the first route is popped.
      final first = pushPageOnce<int>(
        home,
        AgroPageRoute(
          builder: (_) =>
              Builder(key: const ValueKey('screen'), builder: screen),
        ),
      );
      final second = pushPageOnce<int>(
        home,
        AgroPageRoute(
          builder: (_) =>
              Builder(key: const ValueKey('screen'), builder: screen),
        ),
      );
      await tester.pumpAndSettle();
      expect(await second, isNull);
      expect(duration, Duration.zero);
      Navigator.of(home).pop(3);
      await tester.pumpAndSettle();
      expect(await first, 3);
      expect(find.text('Origen'), findsOneWidget);
    },
  );
}
