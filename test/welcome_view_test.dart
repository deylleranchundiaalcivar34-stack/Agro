import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proyecto_agro/features/auth/presentation/views/welcome_view.dart';

void main() {
  late GoRouter router;
  setUp(() => router = _router());
  tearDown(() => router.dispose());

  testWidgets('entrada coordinada de 1450 ms que termina sin repetir', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    final logo = find.byKey(const ValueKey('welcome-logo'));
    final name = find.byKey(const ValueKey('welcome-name'));
    final actions = find.byKey(const ValueKey('welcome-actions'));
    expect(tester.widget<FadeTransition>(logo).opacity.value, 0);
    expect(tester.widget<FadeTransition>(actions).opacity.value, .65);
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.widget<FadeTransition>(logo).opacity.value,
      greaterThan(tester.widget<FadeTransition>(name).opacity.value),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<FadeTransition>(logo).opacity.value, 1);
    expect(tester.widget<FadeTransition>(actions).opacity.value, 1);
    expect(find.bySemanticsLabel('Logo de Agro+'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('movimiento reducido presenta el estado final inmediatamente', (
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
    expect(
      tester
          .widget<FadeTransition>(find.byKey(const ValueKey('welcome-logo')))
          .opacity
          .value,
      1,
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final entry in [
    ('Iniciar sesión', 'Destino login'),
    ('Crear cuenta', 'Destino registro'),
    ('Acceso administrativo', 'Destino admin'),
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
      await tester.ensureVisible(find.text('Acceso administrativo'));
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
