import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/auth/presentation/views/register_view.dart';
import 'package:proyecto_agro/features/auth/presentation/views/login_view.dart';
import 'package:proyecto_agro/features/auth/presentation/views/forgot_password_view.dart';
import 'package:proyecto_agro/features/auth/presentation/views/reset_password_view.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_scaffold.dart';

class _OfflineService extends SupabaseService {
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
  @override
  User? get currentUser => null;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final entry in <String, Widget>{
    'registro': const RegisterView(),
    'acceso': const LoginView(),
    'recuperacion': const ForgotPasswordView(),
    'nueva contrasena': const ResetPasswordView(),
  }.entries) {
    testWidgets('${entry.key} admite pantalla baja con teclado abierto', (
      tester,
    ) async {
      final service = _OfflineService();
      final auth = AuthViewModel(
        supabaseService: service,
        profileRepository: ProfileRepository(supabaseService: service),
      );
      addTearDown(auth.dispose);
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: auth,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: const EdgeInsets.only(top: 24),
                viewPadding: const EdgeInsets.only(top: 24, bottom: 48),
                viewInsets: const EdgeInsets.only(bottom: 320),
              ),
              child: child!,
            ),
            home: entry.value,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('escribir contrasena conserva el formulario sin reconstruirlo', (
    tester,
  ) async {
    final service = _OfflineService();
    final auth = AuthViewModel(
      supabaseService: service,
      profileRepository: ProfileRepository(supabaseService: service),
    );
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: const MaterialApp(home: RegisterView()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Persona Prueba');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'prueba@example.com',
    );
    await tester.ensureVisible(find.text('Continuar'));
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    final formBefore = tester.widget<Form>(find.byType(Form).first);
    await tester.enterText(find.byType(TextFormField).first, 'Campo2026!');
    await tester.pump();
    expect(
      identical(tester.widget<Form>(find.byType(Form).first), formBefore),
      isTrue,
    );
    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(5));
    await tester.enterText(find.byType(TextFormField).first, 'campo');
    await tester.ensureVisible(find.text('Crear cuenta'));
    await tester.tap(find.text('Crear cuenta'));
    await tester.pumpAndSettle();
    expect(
      find.text('Completa todos los requisitos de la contrasena.'),
      findsOneWidget,
    );
    expect(find.text('Las contrasenas no coinciden.'), findsOneWidget);
  });

  for (final bottom in [24.0, 48.0]) {
    testWidgets('accion inferior respeta margen Android de $bottom', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: EdgeInsets.only(bottom: bottom),
              viewPadding: EdgeInsets.only(bottom: bottom),
            ),
            child: child!,
          ),
          home: ProductScaffold(
            body: const Text('Formulario'),
            bottomNavigationBar: SizedBox(
              key: const Key('bottom-action'),
              height: 48,
              child: FilledButton(
                onPressed: () {},
                child: const Text('Guardar'),
              ),
            ),
          ),
        ),
      );
      expect(
        tester.getBottomLeft(find.byKey(const Key('bottom-action'))).dy,
        640 - bottom,
      );
    });
  }
}
