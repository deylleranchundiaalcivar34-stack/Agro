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
      expect(find.byType(AgroSprout), findsOneWidget);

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
        find.descendant(
          of: find.byType(AgroLoading),
          matching: find.byType(AgroLift),
        ),
        findsNothing,
      );
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );
}
