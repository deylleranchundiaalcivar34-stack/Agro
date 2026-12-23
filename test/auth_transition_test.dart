import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proyecto_agro/core/router/auth_transition.dart';
import 'package:proyecto_agro/core/router/navigation.dart';
import 'package:proyecto_agro/features/auth/presentation/views/welcome_view.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'entrada, regreso y bienvenida conservada; movimiento reducido: $reduced',
      (tester) async {
        late GoRouter router;
        router = GoRouter(
          initialLocation: '/welcome',
          routes: [
            GoRoute(path: '/welcome', builder: (_, _) => const WelcomeView()),
            for (final path in [
              '/auth/login',
              '/auth/register',
              '/auth/forgot-password',
            ])
              GoRoute(
                path: path,
                pageBuilder: (context, state) => authTransitionPage(
                  context: context,
                  key: state.pageKey,
                  child: Scaffold(
                    body: Column(
                      children: [
                        Text('Destino $path'),
                        TextButton(
                          onPressed: () => context.pop(),
                          child: const Text('Volver'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MaterialApp.router(
            routerConfig: router,
            theme: ThemeData(
              pageTransitionsTheme: PageTransitionsTheme(
                builders: {
                  for (final platform in TargetPlatform.values)
                    platform: const AgroFadeTransitionsBuilder(),
                },
              ),
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: child!,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final painter =
            tester
                    .widget<CustomPaint>(
                      find.byKey(const ValueKey('welcome-circle')),
                    )
                    .painter!
                as WelcomeCirclePainter;
        final welcomeMotion = painter.motion;
        for (final destination in [
          '/auth/login',
          '/auth/register',
          '/auth/login?mode=admin',
          '/auth/forgot-password',
        ]) {
          router.push(destination);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
          final page = router.routerDelegate.currentConfiguration.last;
          expect(page.matchedLocation, destination.split('?').first);
          if (!reduced) {
            expect(find.byType(SlideTransition), findsNothing);
            final fades = tester.widgetList<FadeTransition>(
              find.byType(FadeTransition),
            );
            expect(
              fades.any(
                (fade) => fade.opacity.value > 0 && fade.opacity.value < 1,
              ),
              isTrue,
            );
          }
          await tester.pumpAndSettle();
          router.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
          if (!reduced) expect(find.textContaining('Destino'), findsOneWidget);
          await tester.pumpAndSettle();
          final current =
              tester
                      .widget<CustomPaint>(
                        find.byKey(const ValueKey('welcome-circle')),
                      )
                      .painter!
                  as WelcomeCirclePainter;
          expect(identical(current.motion, welcomeMotion), isTrue);
          expect(current.motion.value, 1);
        }
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
