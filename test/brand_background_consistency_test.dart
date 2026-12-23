import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/constants/app_colors.dart';
import 'package:proyecto_agro/core/widgets/agro_loading.dart';
import 'package:proyecto_agro/core/widgets/agro_brand_loading.dart';
import 'package:proyecto_agro/features/auth/presentation/views/welcome_view.dart';
import 'package:proyecto_agro/features/splash/splash_view.dart';

void main() {
  testWidgets(
    'la bienvenida conserva su ilustración y el arranque usa la marca',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: WelcomeView()));
      expect(find.bySemanticsLabel('Logo de Agro+'), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(home: SplashView(autoNavigate: false)),
      );
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        AppColors.background,
      );
      expect(find.byType(AgroBrandMark), findsOneWidget);
      expect(find.bySemanticsLabel('Logo de Agro+'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'la carga comunica su estado con la marca sin movimiento reducido',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(body: AgroLoading('Cargando productores…')),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Cargando productores…'), findsOneWidget);
      expect(find.byType(AgroBrandMark), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        isNull,
        reason:
            'Una carga indeterminada no debe anunciar un porcentaje inventado',
      );
      expect(
        find.descendant(
          of: find.byType(AgroLoading),
          matching: find.byType(AgroLift),
        ),
        findsNothing,
      );
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );
  for (final compact in [false, true]) {
    testWidgets(
      'el módulo usa la marca y barra compartidas, compacto: $compact',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                disableAnimations: true,
                textScaler: TextScaler.linear(1.8),
              ),
              child: Scaffold(
                body: AgroModuleLoading(
                  'Cargando solicitudes…',
                  compact: compact,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AgroBrandLoading), findsOneWidget);
        expect(find.byType(AgroBrandMark), findsOneWidget);
        expect(find.byType(AgroBrandProgress), findsOneWidget);
        expect(find.byType(AgroSprout), findsNothing);
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('el indicador detiene la animación al ocultar su módulo', (
    tester,
  ) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: active,
            child: const AgroModuleLoading('Cargando conversaciones…'),
            builder: (_, enabled, child) =>
                TickerMode(enabled: enabled, child: child!),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.binding.hasScheduledFrame, isTrue);
    active.value = false;
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.byType(AgroBrandMark), findsOneWidget);
  });
}
