import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proyecto_agro/features/auth/presentation/views/welcome_view.dart';

void main() {
  late GoRouter router;
  setUp(() => router = _router());
  tearDown(() => router.dispose());

  testWidgets('circulo viaja y revela la pantalla en una secuencia finita', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    final circle = find.byKey(const ValueKey('welcome-circle'));
    Animation<double> motion() =>
        (tester.widget<CustomPaint>(circle).painter! as WelcomeCirclePainter)
            .motion;
    expect(motion().value, 0);
    await tester.pump(const Duration(milliseconds: 900));
    expect(motion().value, closeTo(.3, .01));
    await tester.pump(const Duration(milliseconds: 900));
    expect(motion().value, closeTo(.6, .01));
    await tester.pumpAndSettle();
    expect(motion().value, 1);
    expect(find.bySemanticsLabel('Logo de Agro+'), findsOneWidget);
    expect(find.text('Agro+'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('movimiento reducido muestra el destino sin expansion', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
      ),
    );
    await tester.pump();
    final painter =
        tester
                .widget<CustomPaint>(
                  find.byKey(const ValueKey('welcome-circle')),
                )
                .painter!
            as WelcomeCirclePainter;
    expect(painter.motion.value, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final entry in [
    ('Iniciar sesión', 'Destino login'),
    ('Crear cuenta', 'Destino registro'),
  ]) {
    testWidgets('acceso inmediato a ${entry.$1} durante la entrada', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.ensureVisible(find.text(entry.$1));
      await tester.tap(find.text(entry.$1));
      await tester.pumpAndSettle();
      expect(find.text(entry.$2), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Del campo a tu mano'), findsOneWidget);
    });
  }

  for (final size in [
    const Size(320, 640),
    const Size(390, 844),
    const Size(800, 600),
  ]) {
    testWidgets('sin desbordamiento con texto ampliado en $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Crear cuenta'));
      expect(find.text('Acceso administrativo'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(find.text('Crear cuenta'), findsOneWidget);
    });
  }
}

GoRouter _router() => GoRouter(
  initialLocation: '/welcome',
  routes: [
    GoRoute(path: '/welcome', builder: (_, _) => const WelcomeView()),
    GoRoute(
      path: '/auth/register',
      builder: (_, _) => const Scaffold(body: Text('Destino registro')),
    ),
    GoRoute(
      path: '/auth/login',
      builder: (_, state) => Scaffold(
        body: Text(
          state.uri.queryParameters['mode'] == 'admin'
              ? 'Destino admin'
              : 'Destino login',
        ),
      ),
    ),
  ],
);
