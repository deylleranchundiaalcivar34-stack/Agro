import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proyecto_agro/features/home/presentation/widgets/home_role_shortcuts.dart';

void main() {
  for (final producer in [true, false]) {
    testWidgets(
      'accesos compactos respetan el rol ${producer ? 'productor' : 'comprador'}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(
                body: SingleChildScrollView(
                  child: HomeRoleShortcuts(producer: producer, canManage: true),
                ),
              ),
            ),
            for (final path in [
              '/products',
              '/profile/orders',
              '/profile/recorridos',
              '/profile/visitas',
              '/profile/reportes',
            ])
              GoRoute(
                path: path,
                builder: (_, state) =>
                    Scaffold(body: Text('Destino ${state.uri}')),
              ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(1.8)),
              child: child!,
            ),
          ),
        );
        expect(
          find.text(producer ? 'Mi inventario' : 'Mis pedidos'),
          findsOneWidget,
        );
        expect(
          find.text(producer ? 'Mis visitas' : 'Mi inventario'),
          findsNothing,
        );
        await tester.tap(find.text(producer ? 'Mi inventario' : 'Mis pedidos'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Destino ${producer ? '/products?mine=true' : '/profile/orders'}',
          ),
          findsOneWidget,
        );
        router.pop();
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(producer ? 'Mis recorridos' : 'Mis visitas'),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Destino ${producer ? '/profile/recorridos' : '/profile/visitas'}',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('Reportes'), producer ? findsOneWidget : findsNothing);
        if (producer) {
          await tester.ensureVisible(find.text('Reportes'));
          await tester.tap(find.text('Reportes'));
          await tester.pumpAndSettle();
          expect(find.text('Destino /profile/reportes'), findsOneWidget);
        }
      },
    );
  }
  testWidgets('modo de consulta no muestra accesos de gestión', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HomeRoleShortcuts(producer: true, canManage: false),
        ),
      ),
    );
    expect(find.byType(OutlinedButton), findsNothing);
  });
}
