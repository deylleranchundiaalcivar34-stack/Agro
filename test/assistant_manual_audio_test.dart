import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/assistant/data/assistant_audio.dart';
import 'package:proyecto_agro/features/assistant/data/assistant_service.dart';
import 'package:proyecto_agro/features/assistant/presentation/assistant_view.dart';

import 'assistant_voice_test.dart' show FakeAudio;

void main() {
  testWidgets(
    'sin manos libres, entrar o reanudar no inicia voz ni consultas',
    (tester) async {
      final audio = FakeAudio();
      var queries = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: AssistantConversation(
            owner: 'one',
            role: 'producer',
            audio: audio,
            service: AssistantService(
              account: () => 'one',
              transport: (_) async {
                queries++;
                return {'answer': 'Respuesta de prueba'};
              },
            ),
          ),
        ),
      );
      expect(find.byTooltip('Activar manos libres'), findsNothing);
      expect(find.text('Manos libres'), findsNothing);
      expect(find.byTooltip('Dictar en español'), findsOneWidget);
      expect(find.byTooltip('Enviar consulta'), findsOneWidget);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump(const Duration(seconds: 5));
      expect(audio.dictations, 0);
      expect(audio.reads, isEmpty);
      expect(queries, 0);

      await tester.tap(find.byTooltip('Dictar en español'));
      await tester.pumpAndSettle();
      audio.failed!(
        const AssistantAudioException(
          'No se reconoció una consulta. Reintenta o escribe.',
        ),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(
        audio.dictations,
        1,
        reason: 'El silencio no debe reabrir el micrófono',
      );
      expect(queries, 0);
      expect(audio.reads, isEmpty);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(audio.disposed, isTrue);
    },
  );
}
