import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/chat_contact_dialog.dart';
import 'package:proyecto_agro/features/profile/presentation/widgets/public_profile_avatar.dart';

void main() {
  // Prueba el detalle con poco espacio y texto ampliado.
  testWidgets('mantiene visible el cierre y conserva el detalle del contacto', (
    tester,
  ) async {
    final view = tester.view;
    view.devicePixelRatio = 1;
    view.physicalSize = const Size(320, 320);
    view.padding = const FakeViewPadding(top: 26, bottom: 24);
    addTearDown(view.resetPhysicalSize);
    addTearDown(view.resetDevicePixelRatio);
    addTearDown(view.resetPadding);
    var openedWhatsApp = false;
    const name = 'María Alejandra Fernández Villavicencio';

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.8)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => ChatContactDialog(
                  name: name,
                  subtitle: 'Conversación por Tomate',
                  phone: '+593999999999',
                  onOpenWhatsApp: () => openedWhatsApp = true,
                ),
              ),
              child: const Text('Abrir detalle'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir detalle'));
    await tester.pumpAndSettle();
    expect(find.byType(PublicProfileAvatar), findsOneWidget);
    expect(find.text(name), findsOneWidget);
    expect(find.text('Conversación por Tomate'), findsOneWidget);
    expect(tester.getRect(find.text('Cerrar')).bottom, lessThan(296));
    final whatsApp = find.text('WhatsApp · +593999999999');
    await tester.ensureVisible(whatsApp);
    await tester.pumpAndSettle();
    await tester.tap(whatsApp);
    expect(openedWhatsApp, isTrue);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatContactDialog), findsNothing);

    await tester.tap(find.text('Abrir detalle'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(4, 85));
    await tester.pumpAndSettle();
    expect(find.byType(ChatContactDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
