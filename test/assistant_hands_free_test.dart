import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/assistant/data/assistant_audio.dart';
import 'package:proyecto_agro/features/assistant/data/assistant_service.dart';
import 'package:proyecto_agro/features/assistant/presentation/assistant_view.dart';
import 'package:proyecto_agro/features/assistant/presentation/assistant_voice_controller.dart';

import 'assistant_voice_test.dart' show FakeAudio;

class HandsFreeAudio extends FakeAudio {
  bool microphone = false;
  final microphoneAtRead = <bool>[];
  @override
  Future<void> dictate({
    required ValueChanged<String> onText,
    required VoidCallback onDone,
    required ValueChanged<AssistantAudioException> onError,
  }) async {
    microphone = true;
    await super.dictate(onText: onText, onDone: onDone, onError: onError);
  }

  @override
  Future<void> stop() async {
    microphone = false;
    await super.stop();
  }

  @override
  Future<void> read(String text) {
    microphoneAtRead.add(microphone);
    return super.read(text);
  }
}

const pause = Duration(milliseconds: 500);

void main() {
  testWidgets(
    'doble pulsación abre un solo consentimiento y cancelar no activa audio',
    (tester) async {
      final audio = HandsFreeAudio();
      await tester.pumpWidget(
        MaterialApp(
          home: AssistantConversation(
            owner: 'one',
            role: 'buyer',
            audio: audio,
            service: AssistantService(
              account: () => 'one',
              transport: (_) async => {'answer': 'Respuesta'},
            ),
          ),
        ),
      );
      final activate = find.byTooltip('Activar manos libres');
      final open = tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Manos libres'))
          .onPressed!;
      open();
      open();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(audio.dictations, 0);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(audio.microphone, isFalse);
      await tester.tap(activate);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'alterna turnos sin eco y agrupa los resultados finales duplicados',
    (tester) async {
      final audio = HandsFreeAudio();
      final questions = <String>[];
      final microphoneAtQuery = <bool>[];
      final voice = AssistantVoiceController(audio);
      await voice.startHandsFree(
        onTranscript: (_) {},
        onQuestion: (question, active) async {
          microphoneAtQuery.add(audio.microphone);
          questions.add(question);
          return 'Respuesta de Gemini';
        },
      );
      final previousTranscript = audio.transcript!;
      final previousDone = audio.done!;
      audio.transcript!('Mis productos');
      audio.done!();
      audio.done!();
      previousTranscript('Mis productos disponibles');
      await tester.pump(pause);
      expect(
        questions,
        ['Mis productos disponibles'],
        reason:
            'modo=${voice.handsFree}, estado=${voice.note}, paradas=${audio.stops}',
      );
      expect(microphoneAtQuery, [false]);
      expect(audio.reads, ['Respuesta de Gemini']);
      expect(audio.microphoneAtRead, [false]);
      expect(audio.microphone, isFalse);
      previousTranscript('Respuesta de Gemini');
      previousDone();
      await tester.pump(const Duration(seconds: 2));
      expect(questions, hasLength(1));
      expect(audio.dictations, 1);
      audio.reading!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 499));
      expect(audio.microphone, isFalse);
      await tester.pump(const Duration(milliseconds: 1));
      expect(audio.dictations, 2);
      expect(audio.microphone, isTrue);
      audio.transcript!('Mi siguiente visita');
      audio.done!();
      await tester.pump(pause);
      expect(questions, ['Mis productos disponibles', 'Mi siguiente visita']);
      expect(audio.microphoneAtRead, [false, false]);
      voice.dispose();
      await tester.pump(const Duration(seconds: 1));
      expect(audio.microphone, isFalse);
      expect(audio.dictations, 2);
    },
  );

  testWidgets(
    'detener invalida una respuesta pendiente sin reabrir micrófono ni leerla',
    (tester) async {
      final audio = HandsFreeAudio();
      final pending = Completer<String?>();
      final voice = AssistantVoiceController(audio);
      bool Function()? turnActive;
      await voice.startHandsFree(
        onTranscript: (_) {},
        onQuestion: (_, active) {
          turnActive = active;
          return pending.future;
        },
      );
      audio.transcript!('Próxima visita');
      audio.done!();
      await tester.pump(pause);
      expect(turnActive!(), isTrue);
      await voice.interrupt();
      expect(turnActive!(), isFalse);
      pending.complete('Respuesta tardía');
      await tester.pump(const Duration(seconds: 3));
      expect(voice.handsFree, isFalse);
      expect(audio.microphone, isFalse);
      expect(audio.reads, isEmpty);
      expect(audio.dictations, 1);
      voice.dispose();
    },
  );

  testWidgets(
    'silencio reinicia sin consumir Gemini; permisos y errores detienen el modo',
    (tester) async {
      final audio = HandsFreeAudio();
      var calls = 0;
      final voice = AssistantVoiceController(audio);
      await voice.startHandsFree(
        onTranscript: (_) {},
        onQuestion: (_, _) async {
          calls++;
          return null;
        },
      );
      audio.failed!(const AssistantAudioException('Silencio', noSpeech: true));
      await tester.pump();
      await tester.pump(pause);
      expect(voice.handsFree, isTrue);
      expect(audio.dictations, 2);
      expect(calls, 0);
      audio.failed!(
        const AssistantAudioException('Permiso denegado', permission: true),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(voice.handsFree, isFalse);
      expect(voice.permissionDenied, isTrue);
      expect(audio.microphone, isFalse);
      await voice.startHandsFree(
        onTranscript: (_) {},
        onQuestion: (_, _) async => null,
      );
      audio.transcript!('Consulta sin conexión');
      audio.done!();
      await tester.pump(pause);
      expect(voice.handsFree, isFalse);
      expect(audio.microphone, isFalse);
      expect(audio.reads, isEmpty);
      voice.dispose();
    },
  );

  testWidgets(
    'activación explícita y parada visible mientras espera la respuesta',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final audio = HandsFreeAudio();
      final pending = Completer<Map<String, dynamic>>();
      var calls = 0;
      final service = AssistantService(
        account: () => 'one',
        transport: (_) {
          calls++;
          return pending.future;
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AssistantConversation(
            owner: 'one',
            role: 'producer',
            service: service,
            audio: audio,
          ),
        ),
      );
      expect(audio.dictations, 0);
      await tester.tap(find.byTooltip('Activar manos libres'));
      await tester.pumpAndSettle();
      expect(audio.dictations, 0);
      await tester.tap(find.text('Activar'));
      await tester.pumpAndSettle();
      expect(audio.microphone, isTrue);
      audio.transcript!('Mis productos');
      audio.done!();
      await tester.pump(pause);
      await tester.pump();
      expect(calls, 1);
      expect(audio.microphone, isFalse);
      await tester.tap(find.byTooltip('Detener manos libres'));
      // La petición sigue pendiente y su indicador permanece animado.
      await tester.pump();
      pending.complete({'answer': 'Respuesta pendiente'});
      await tester.pumpAndSettle();
      expect(find.byTooltip('Detener manos libres'), findsNothing);
      expect(find.text('Respuesta pendiente'), findsOneWidget);
      expect(audio.reads, isEmpty);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'respeta la espera entre consultas y detener cancela el envío aún no iniciado',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final audio = HandsFreeAudio();
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: AssistantConversation(
            owner: 'one',
            role: 'buyer',
            audio: audio,
            service: AssistantService(
              account: () => 'one',
              transport: (_) async {
                calls++;
                return {'answer': 'Orientación'};
              },
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Activar manos libres'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Activar'));
      await tester.pumpAndSettle();
      audio.transcript!('Primera consulta');
      audio.done!();
      await tester.pump(pause);
      await tester.pump();
      expect(calls, 1);
      audio.reading!.complete();
      await tester.pump();
      await tester.pump(pause);
      expect(audio.microphone, isTrue);
      audio.transcript!('Segunda consulta');
      audio.done!();
      await tester.pump(pause);
      await tester.pump();
      expect(calls, 1);
      expect(audio.microphone, isFalse);
      await tester.tap(find.byTooltip('Detener manos libres'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(audio.reads, hasLength(1));
      expect(audio.microphone, isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'salir de la pantalla o pasar a segundo plano desactiva sin reanudar',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final audio = HandsFreeAudio();
      await tester.pumpWidget(
        MaterialApp(
          home: AssistantConversation(
            owner: 'one',
            role: 'buyer',
            service: AssistantService(account: () => 'one'),
            audio: audio,
          ),
        ),
      );
      Future<void> activate() async {
        await tester.tap(find.byTooltip('Activar manos libres'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Activar'));
        await tester.pumpAndSettle();
      }

      await activate();
      expect(audio.microphone, isTrue);
      final context = tester.element(find.byType(AssistantConversation));
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Otra pantalla')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(audio.microphone, isFalse);
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Detener manos libres'), findsNothing);
      await activate();
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      expect(audio.microphone, isFalse);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.byTooltip('Detener manos libres'), findsNothing);
      final count = audio.dictations;
      await tester.pump(const Duration(seconds: 5));
      expect(audio.dictations, count);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
