import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/assistant/data/assistant_service.dart';
import 'package:proyecto_agro/features/assistant/presentation/assistant_chat_widgets.dart';
import 'package:proyecto_agro/features/assistant/presentation/assistant_view.dart';

import 'assistant_voice_test.dart' show FakeAudio;

void main() {
  testWidgets(
    'explorar una respuesta conserva el desplazamiento al cambiar el teclado',
    (tester) async {
      tester.view.physicalSize = const Size(390, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          home: AssistantConversation(
            owner: 'test',
            role: 'buyer',
            audio: FakeAudio(),
            service: AssistantService(
              account: () => 'test',
              transport: (_) async => {
                'answer': List.filled(
                  35,
                  'Información pública autorizada del catálogo.',
                ).join('\n\n'),
              },
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'Busca productos');
      await tester.tap(find.byTooltip('Enviar consulta'));
      await tester.pumpAndSettle();
      final list = find.byType(ListView);
      await tester.drag(list, const Offset(0, 260));
      await tester.pumpAndSettle();
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      );
      final position = scroll.position.pixels;
      expect(position, greaterThan(0));
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, closeTo(position, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'estados distinguibles con texto ampliado y sin sustituir errores de cuota por desconexión',
    (tester) async {
      for (final state in [
        (
          const AssistantActivity(listening: true),
          'Escuchando en español',
          Icons.mic_none_rounded,
        ),
        (const AssistantActivity(busy: true), 'Procesando tu consulta', null),
        (
          const AssistantActivity(speaking: true),
          'Respondiendo en voz alta',
          Icons.volume_up_outlined,
        ),
        (
          const AssistantActivity(error: 'Sin conexión'),
          'No se pudo conectar',
          Icons.wifi_off_outlined,
        ),
        (
          const AssistantActivity(error: 'Límite de consultas alcanzado.'),
          'No se pudo completar la consulta',
          Icons.error_outline,
        ),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 288,
                  child: MediaQuery(
                    data: const MediaQueryData(
                      textScaler: TextScaler.linear(1.6),
                    ),
                    child: state.$1,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text(state.$2), findsOneWidget);
        if (state.$3 != null) expect(find.byIcon(state.$3!), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'chat adapta teclado y anchura sin perder envío, borrador ni énfasis de respuesta',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      for (final size in [const Size(320, 568), const Size(1024, 768)]) {
        tester.view.physicalSize = size;
        tester.view.viewInsets = const FakeViewPadding();
        final pending = Completer<Map<String, dynamic>>();
        var calls = 0;
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(size),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(1.6)),
              child: child!,
            ),
            home: AssistantConversation(
              owner: 'test',
              role: 'buyer',
              audio: FakeAudio(),
              service: AssistantService(
                account: () => 'test',
                transport: (_) {
                  calls++;
                  return pending.future;
                },
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), 'Busco aguacate');
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await tester.pumpAndSettle();
        final send = find.byTooltip('Enviar consulta');
        expect(
          tester.getBottomRight(send).dy,
          lessThanOrEqualTo(size.height - 240),
        );
        await tester.tap(send);
        await tester.pump();
        expect(calls, 1);
        expect(find.text('Procesando tu consulta'), findsOneWidget);
        expect(tester.takeException(), isNull);
        pending.complete({
          'answer': 'Consulta **Aguacate** a su precio publicado. **',
        });
        await tester.pumpAndSettle();
        expect(
          find.text('Consulta Aguacate a su precio publicado. **'),
          findsOneWidget,
        );
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
        expect(
          tester.getSize(find.byType(LayoutBuilder).first).width,
          lessThanOrEqualTo(760),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
