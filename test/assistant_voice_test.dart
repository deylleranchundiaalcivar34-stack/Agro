import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/assistant/data/assistant_audio.dart';
import 'package:proyecto_agro/features/assistant/data/assistant_service.dart';
import 'package:proyecto_agro/features/assistant/presentation/assistant_view.dart';
import 'package:proyecto_agro/features/assistant/presentation/assistant_voice_controller.dart';

class FakeAudio implements AssistantAudio {
  @override
  VoidCallback? onInterrupted;
  ValueChanged<String>? transcript;
  VoidCallback? done;
  ValueChanged<AssistantAudioException>? failed;
  AssistantAudioException? failure;
  Completer<void>? initialization, reading;
  int stops = 0, dictations = 0;
  bool disposed = false;
  final reads = <String>[];
  @override
  Future<void> dictate({
    required ValueChanged<String> onText,
    required VoidCallback onDone,
    required ValueChanged<AssistantAudioException> onError,
  }) async {
    dictations++;
    transcript = onText;
    done = onDone;
    failed = onError;
    if (initialization != null) await initialization!.future;
    if (failure != null) throw failure!;
  }

  @override
  Future<void> finishDictation() async => done?.call();
  @override
  Future<void> read(String text) async {
    reads.add(text);
    reading = Completer<void>();
    await reading!.future;
  }

  @override
  Future<void> stop() async {
    stops++;
    if (reading != null && !reading!.isCompleted) reading!.complete();
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await stop();
  }
}

void main() {
  test('dictado parcial y final no envía automáticamente y descarta resultados tardíos al editar', () async {
    final audio = FakeAudio();
    final controller = AssistantVoiceController(audio);
    var text = '';
    await controller.dictate((value) => text = value);
    audio.transcript!('Mis productos');
    await controller.finishDictation();
    audio.transcript!('Mis productos disponibles');
    expect(text, 'Mis productos disponibles');
    controller.textEdited();
    text = 'Texto corregido';
    audio.transcript!('Resultado antiguo');
    expect(text, 'Texto corregido');
    expect(audio.reads, isEmpty);
    controller.dispose();
  });

  test(
    'permiso denegado y red fallida liberan el micrófono y permiten reintentar',
    () async {
      final audio = FakeAudio()
        ..failure = const AssistantAudioException(
          'Permite el micrófono',
          permission: true,
        );
      final controller = AssistantVoiceController(audio);
      await controller.dictate((_) {});
      expect(controller.permissionDenied, isTrue);
      expect(controller.listening || controller.preparing, isFalse);
      audio.failure = null;
      await controller.dictate((_) {});
      audio.failed!(const AssistantAudioException('Sin conexión'));
      expect(controller.note, 'Sin conexión');
      expect(controller.listening, isFalse);
      await controller.dictate((_) {});
      expect(controller.listening, isTrue);
      controller.dispose();
    },
  );

  test(
    'cancelar durante inicialización evita reactivar el micrófono',
    () async {
      final audio = FakeAudio()..initialization = Completer<void>();
      final controller = AssistantVoiceController(audio);
      final pending = controller.dictate(
        (_) => fail('Resultado después de cancelar'),
      );
      await Future<void>.delayed(Duration.zero);
      await controller.interrupt();
      audio.initialization!.complete();
      await pending;
      audio.transcript!('Tardío');
      expect(controller.listening || controller.preparing, isFalse);
      controller.dispose();
    },
  );

  test(
    'interrupción o desconexión de auriculares detiene la voz sin reanudar',
    () async {
      final audio = FakeAudio();
      final controller = AssistantVoiceController(audio);
      final pending = controller.read('Respuesta privada');
      await Future<void>.delayed(Duration.zero);
      expect(controller.speakingText, 'Respuesta privada');
      audio.onInterrupted!();
      await pending;
      expect(controller.speakingText, isNull);
      expect(controller.note, contains('interrumpido'));
      expect(audio.reads, hasLength(1));
      controller.dispose();
      expect(audio.disposed, isTrue);
    },
  );

  test('lectura larga respeta límites, español y caracteres Unicode', () {
    final source = '**Pronóstico agrícola** ${'á ☀️ 🌱 ' * 1000}';
    final chunks = assistantSpeechChunks(source).toList();
    expect(chunks.length, greaterThan(1));
    expect(
      chunks.every((chunk) => chunk.isNotEmpty && chunk.length <= 3000),
      isTrue,
    );
    expect(chunks.join(' '), source.replaceAll('*', '').trim());
  });

  testWidgets(
    'dicta, revisa, envía texto y escucha únicamente por acción explícita',
    (tester) async {
      final audio = FakeAudio();
      final questions = <String>[];
      final service = AssistantService(
        account: () => 'one',
        transport: (body) async {
          questions.add(body['question'] as String);
          return {'answer': 'Tienes una visita pendiente.'};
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
      await tester.enterText(find.byType(TextField), 'Consulta:');
      await tester.tap(find.byTooltip('Dictar en español'));
      await tester.pumpAndSettle();
      audio.transcript!('mis próximas visitas');
      await tester.pump();
      expect(questions, isEmpty);
      await tester.tap(find.byTooltip('Detener dictado'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Consulta: mis próximas visitas',
      );
      await tester.tap(find.byTooltip('Enviar consulta'));
      await tester.pumpAndSettle();
      expect(questions, ['Consulta: mis próximas visitas']);
      expect(audio.reads, isEmpty);
      await tester.tap(find.text('Escuchar respuesta'));
      await tester.pumpAndSettle();
      expect(audio.reads, ['Tienes una visita pendiente.']);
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
      await tester.pumpAndSettle();
      expect(find.text('Detener lectura'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      expect(audio.disposed, isTrue);
    },
  );

  testWidgets(
    'sin conexión conserva el borrador y permite texto con teclado y escala ampliada',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = FakeAudio()
        ..failure = const AssistantAudioException('Sin conexión para dictar');
      final service = AssistantService(
        account: () => 'one',
        transport: (_) async => throw StateError('Sin conexión'),
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.4)),
            child: child!,
          ),
          home: AssistantConversation(
            owner: 'one',
            role: 'buyer',
            service: service,
            audio: audio,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'Mi consulta guardada');
      await tester.tap(find.byTooltip('Dictar en español'));
      await tester.pumpAndSettle();
      expect(find.text('Sin conexión para dictar'), findsOneWidget);
      await tester.tap(find.byTooltip('Enviar consulta'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Mi consulta guardada',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
    },
  );
}
