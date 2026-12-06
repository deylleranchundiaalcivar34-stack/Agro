import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proyecto_agro/core/constants/app_colors.dart';
import 'package:proyecto_agro/core/widgets/agro_loading.dart';
import 'package:proyecto_agro/features/auth/presentation/views/welcome_view.dart';

void main() {
  late GoRouter router;

  setUp(() => router = _router());
  tearDown(() => router.dispose());

  testWidgets('muestra ilustración, frase y tres acciones', (tester) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.byType(AgroSprout), findsOneWidget);
    expect(find.text('Del campo a tu mano'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(find.text('Acceso administrativo'), findsOneWidget);
  });

  testWidgets('conserva la bienvenida verde con el logo de Agro+', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      AppColors.primary,
    );
    expect(find.bySemanticsLabel('Logo de Agro+'), findsOneWidget);
  });

  testWidgets('anima el motivo al entrar y al elegir otra frase', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    final lift = find.byType(AgroLift);
    expect(tester.widget<AgroLift>(lift).progress, lessThan(1));
    await tester.pumpAndSettle();
    expect(tester.widget<AgroLift>(lift).progress, 1);

    await tester.tap(find.byTooltip('Frase 3 de 3'));
    await tester.pump();
    expect(tester.widget<AgroLift>(lift).progress, lessThan(1));
    await tester.pumpAndSettle();
    expect(tester.widget<AgroLift>(lift).progress, 1);
    expect(
      find.text('Descubre zonas públicas y conversa por chat.'),
      findsOneWidget,
    );
  });

  testWidgets('muestra los tres accesos en una pantalla vertical de celular', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    for (final label in [
      'Iniciar sesión',
      'Crear cuenta',
      'Acceso administrativo',
    ]) {
      expect(tester.getRect(find.text(label)).bottom, lessThan(800));
    }
    expect(
      tester.getRect(find.text('Iniciar sesión')).top,
      tester.getRect(find.text('Crear cuenta')).top,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('permite recorrer las frases deslizando horizontalmente', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(
      find.text('Publica tus cosechas y conecta con compradores.'),
      findsOneWidget,
    );

    await tester.drag(
      find.byKey(const ValueKey('welcome-phrases')),
      const Offset(-260, 0),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Explora productos de productores agrícolas.'),
      findsOneWidget,
    );
  });

  testWidgets('las frases permanecen quietas hasta una accion manual', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    expect(
      find.text('Publica tus cosechas y conecta con compradores.'),
      findsOneWidget,
    );
    await tester.drag(
      find.byKey(const ValueKey('welcome-phrases')),
      const Offset(-260, 0),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    expect(
      find.text('Explora productos de productores agrícolas.'),
      findsOneWidget,
    );
  });

  testWidgets('respeta reducir movimiento y deja las frases manuales', (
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
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 12));

    expect(tester.widget<AgroLift>(find.byType(AgroLift)).progress, 1);
    expect(
      find.text('Publica tus cosechas y conecta con compradores.'),
      findsOneWidget,
    );
    expect(
      find.text('Explora productos de productores agrícolas.'),
      findsNothing,
    );
  });

  testWidgets('no desborda en movil angosto con texto ampliado', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(find.text('Acceso administrativo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('iniciar sesion abre login y Atras vuelve a la bienvenida', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();

    expect(find.text('Destino login'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Del campo a tu mano'), findsOneWidget);
  });

  testWidgets('crear cuenta abre el registro existente', (tester) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear cuenta'));
    await tester.pumpAndSettle();

    expect(find.text('Destino registro'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Del campo a tu mano'), findsOneWidget);
  });

  testWidgets('acceso administrativo conserva el modo admin', (tester) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Acceso administrativo'));
    await tester.pumpAndSettle();

    expect(find.text('Destino admin'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Del campo a tu mano'), findsOneWidget);
  });
}

GoRouter _router() => GoRouter(
  initialLocation: '/welcome',
  routes: [
    GoRoute(path: '/welcome', builder: (context, state) => const WelcomeView()),
    GoRoute(
      path: '/home',
      builder: (context, state) => const Scaffold(body: Text('Destino home')),
    ),
    GoRoute(
      path: '/auth/register',
      builder: (context, state) =>
          const Scaffold(body: Text('Destino registro')),
    ),
    GoRoute(
      path: '/auth/login',
      builder: (context, state) => Scaffold(
        body: Text(
          state.uri.queryParameters['mode'] == 'admin'
              ? 'Destino admin'
              : 'Destino login',
        ),
      ),
    ),
  ],
);
