import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/assistant/data/assistant_audio.dart';
import 'package:speech_to_text/speech_to_text.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const speechChannel = MethodChannel('plugin.csdcorp.com/speech_to_text');
  const sessionChannel = MethodChannel('com.ryanheise.audio_session');
  const ttsChannel = MethodChannel('flutter_tts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  var permission = true;
  var grantOnRequest = true;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls.clear();
    permission = grantOnRequest = true;
    messenger.setMockMethodCallHandler(speechChannel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'has_permission' => permission,
        'initialize' => permission = grantOnRequest,
        'locales' => ['es_EC:Español (Ecuador)'],
        'listen' => true,
        _ => null,
      };
    });
    messenger.setMockMethodCallHandler(sessionChannel, (call) async {
      calls.add('session.${call.method}');
      return null;
    });
    messenger.setMockMethodCallHandler(ttsChannel, (_) async => 1);
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    for (final channel in [speechChannel, sessionChannel, ttsChannel]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test(
    'Android reconoce en español sin reclamar el foco del reconocedor',
    () async {
      final audio = DeviceAssistantAudio(
        speech: SpeechToText.withMethodChannel(),
      );
      expect(
        calls,
        isEmpty,
        reason: 'No solicita audio ni permisos al crear el adaptador',
      );
      await audio.dictate(onText: (_) {}, onDone: () {}, onError: (_) {});
      expect(
        calls,
        containsAllInOrder([
          'initialize',
          'has_permission',
          'locales',
          'listen',
        ]),
      );
      expect(calls, isNot(contains('session.setConfiguration')));
      await audio.stop();
      expect(calls, contains('cancel'));
      await audio.dispose();
    },
  );

  test('permiso revocado bloquea captura y habilitarlo en ajustes permite reintentar', () async {
    final audio = DeviceAssistantAudio(
      speech: SpeechToText.withMethodChannel(),
    );
    Future<void> dictate() =>
        audio.dictate(onText: (_) {}, onDone: () {}, onError: (_) {});
    await dictate();
    await audio.stop();
    calls.clear();
    permission = grantOnRequest = false;
    await expectLater(
      dictate(),
      throwsA(
        isA<AssistantAudioException>().having(
          (e) => e.permission,
          'permiso',
          isTrue,
        ),
      ),
    );
    expect(calls, contains('has_permission'));
    expect(calls, isNot(contains('listen')));
    permission = true;
    calls.clear();
    await dictate();
    expect(calls, containsAllInOrder(['has_permission', 'locales', 'listen']));
    await audio.dispose();
  });
}
