import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/splash/startup_loading_view.dart';
import 'package:proyecto_agro/main.dart' as agro;

void main() {
  // El arranque avisa antes de conectar si faltan definiciones públicas.
  testWidgets(
    'el arranque sin configuración pública muestra un aviso de compilación',
    (tester) async {
      await agro.main();
      await tester.pump();
      await tester.pump();

      expect(
        find.text(
          'Falta la configuración pública de Supabase en esta compilación.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    skip:
        const bool.hasEnvironment('SUPABASE_URL') &&
        const bool.hasEnvironment('SUPABASE_ANON_KEY'),
  );

  testWidgets(
    'sin sesion no destella preparacion durante una recuperacion breve',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: StartupLoadingView(sessionAvailable: false)),
      );
      expect(find.bySemanticsLabel('Logo de Agro+'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Preparando tu espacio...'), findsNothing);
      // El destino puede sustituir la pantalla de inmediato: no hay espera minima.
      await tester.pumpWidget(const MaterialApp(home: Text('Bienvenida')));
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Bienvenida'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('sesion persistida conserva preparacion si sigue cargando', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: StartupLoadingView()));
    await tester.pump(const Duration(milliseconds: 301));
    expect(find.text('Preparando tu espacio...'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'carga lenta sin sesion y errores tienen informacion y reintento',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: StartupLoadingView(sessionAvailable: false)),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Preparando tu espacio...'), findsNothing);
      expect(find.text('Comprobando sesión…'), findsOneWidget);
      await tester.pumpWidget(
        const MaterialApp(
          home: StartupLoadingView(errorMessage: 'Sin conexion'),
        ),
      );
      expect(find.text('Sin conexion'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
