import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

class AssistantAudioException implements Exception {
  const AssistantAudioException(
    this.message, {
    this.permission = false,
    this.noSpeech = false,
  });
  final String message;
  final bool permission;
  final bool noSpeech;
}

abstract class AssistantAudio {
  set onInterrupted(VoidCallback? callback);
  Future<void> dictate({
    required ValueChanged<String> onText,
    required VoidCallback onDone,
    required ValueChanged<AssistantAudioException> onError,
  });
  Future<void> finishDictation();
  Future<void> read(String text);
  Future<void> stop();
  Future<void> dispose();
}

/// Audio del sistema, sin archivos, claves de Gemini ni envíos de audio a AGRO+.
class DeviceAssistantAudio implements AssistantAudio {
  DeviceAssistantAudio({SpeechToText? speech})
    : _speech = speech ?? SpeechToText();
  final SpeechToText _speech;
  final _tts = FlutterTts();
  AudioSession? _session;
  StreamSubscription<AudioInterruptionEvent>? _interruptions;
  StreamSubscription<void>? _noisy;
  @override
  VoidCallback? onInterrupted;
  bool _closed = false;
  bool _ownsFocus = false;
  int _version = 0;
  bool _current(int version) => !_closed && version == _version;

  Future<void> _focus(int version, {required bool microphone}) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    final session = _session ??= await AudioSession.instance;
    if (!_current(version)) return;
    _interruptions ??= session.interruptionEventStream.listen((event) {
      if (event.begin && _ownsFocus) onInterrupted?.call();
    });
    _noisy ??= session.becomingNoisyEventStream.listen((_) {
      if (_ownsFocus || _speech.isListening) onInterrupted?.call();
    });
    // El reconocedor de Android pide su propio foco; competir con él cancela el dictado.
    if (microphone && defaultTargetPlatform == TargetPlatform.android) {
      await _releaseFocus();
      return;
    }
    await session.configure(
      AudioSessionConfiguration(
        avAudioSessionCategory: microphone
            ? AVAudioSessionCategory.playAndRecord
            : AVAudioSessionCategory.playback,
        avAudioSessionMode: microphone
            ? AVAudioSessionMode.measurement
            : AVAudioSessionMode.spokenAudio,
        androidAudioAttributes: const AndroidAudioAttributes(
          contentType: AndroidAudioContentType.speech,
          usage: AndroidAudioUsage.assistanceAccessibility,
        ),
        androidAudioFocusGainType: AndroidAudioFocusGainType.gainTransient,
        androidWillPauseWhenDucked: true,
      ),
    );
    if (_current(version)) {
      _ownsFocus = true;
      try {
        if (!await session.setActive(true)) {
          throw const AssistantAudioException(
            'El audio está ocupado. Puedes continuar por texto.',
          );
        }
      } catch (_) {
        _ownsFocus = false;
        rethrow;
      }
    }
  }

  @override
  Future<void> dictate({
    required ValueChanged<String> onText,
    required VoidCallback onDone,
    required ValueChanged<AssistantAudioException> onError,
  }) async {
    final version = ++_version;
    void done() {
      if (_current(version)) {
        // No cancela los últimos resultados de reconocimiento.
        unawaited(_releaseFocus());
        onDone();
      }
    }

    void failed(String code) {
      if (!_current(version)) return;
      final permission = code.contains('permission');
      onError(
        AssistantAudioException(
          permission
              ? 'Permite el micrófono y el reconocimiento de voz en Ajustes.'
              : code.contains('network')
              ? 'El dictado no tiene conexión. Conserva tu consulta y continúa por texto.'
              : code.contains('no_match') || code.contains('speech_timeout')
              ? 'No se reconoció una consulta. Reintenta o escribe.'
              : 'No se pudo completar el dictado. Reintenta o continúa por texto.',
          permission: permission,
          noSpeech:
              code.contains('no_match') || code.contains('speech_timeout'),
        ),
      );
    }

    // El plugin conserva una única instancia; actualiza los callbacks al reabrir.
    _speech.errorListener = (error) => failed(error.errorMsg);
    _speech.statusListener = (status) {
      if (status == SpeechToText.doneStatus) done();
    };
    final available = await _speech.initialize(
      onError: _speech.errorListener,
      onStatus: _speech.statusListener,
      options: [SpeechToText.androidNoBluetooth],
    );
    if (!_current(version)) return;
    // initialize conserva su resultado; verifica el permiso real en cada intento.
    final permission = !await _speech.hasPermission;
    if (!_current(version)) return;
    if (!available || permission) {
      throw AssistantAudioException(
        permission
            ? 'Permite el micrófono y el reconocimiento de voz en Ajustes.'
            : 'El dispositivo no tiene dictado disponible. Puedes escribir tu consulta.',
        permission: permission,
      );
    }
    final locales = await _speech.locales();
    if (!_current(version)) return;
    final spanish = locales.where(
      (locale) =>
          locale.localeId.toLowerCase().replaceAll('_', '-').startsWith('es'),
    );
    if (spanish.isEmpty) {
      throw const AssistantAudioException(
        'No hay reconocimiento en español disponible. Puedes continuar por texto.',
      );
    }
    final locale = spanish.firstWhere(
      (locale) => locale.localeId.replaceAll('_', '-').toLowerCase() == 'es-ec',
      orElse: () => spanish.first,
    );
    await _focus(version, microphone: true);
    if (!_current(version)) return;
    await _speech.listen(
      onResult: (result) {
        if (_current(version)) {
          onText(result.recognizedWords);
          if (result.finalResult) done();
        }
      },
      listenOptions: SpeechListenOptions(
        localeId: locale.localeId,
        listenMode: ListenMode.dictation,
        cancelOnError: true,
        partialResults: true,
        listenFor: const Duration(seconds: 45),
        pauseFor: const Duration(seconds: 4),
      ),
    );
  }

  @override
  Future<void> finishDictation() => _speech.stop();

  @override
  Future<void> read(String text) async {
    final version = ++_version;
    final voices = await _tts.getVoices;
    if (!_current(version)) return;
    final spanish = (voices as List)
        .whereType<Map>()
        .where(
          (voice) => voice['locale'].toString().toLowerCase().startsWith('es'),
        )
        .toList();
    if (spanish.isEmpty) {
      throw const AssistantAudioException(
        'No hay una voz en español instalada. La respuesta sigue disponible por texto.',
      );
    }
    // Prefiere una voz instalada para poder leer respuestas sin conexión.
    final voice = spanish.firstWhere(
      (voice) => voice['network_required']?.toString() == '0',
      orElse: () => spanish.first,
    );
    await _tts.setLanguage(voice['locale'].toString());
    if (!_current(version)) return;
    await _tts.setVoice({
      'name': voice['name'].toString(),
      'locale': voice['locale'].toString(),
    });
    await _tts.awaitSpeakCompletion(true);
    await _tts.setSpeechRate(.48);
    if (!_current(version)) return;
    await _focus(version, microphone: false);
    for (final chunk in assistantSpeechChunks(text)) {
      if (!_current(version)) return;
      final failed = Completer<void>();
      _tts.setErrorHandler((_) {
        if (!failed.isCompleted) {
          failed.completeError(
            const AssistantAudioException(
              'La voz no está disponible o necesita conexión. Puedes leer la respuesta.',
            ),
          );
        }
      });
      final result = await Future.any<dynamic>([
        _tts.speak(chunk),
        failed.future,
      ]).timeout(const Duration(minutes: 4));
      if (result != 1 && _current(version)) {
        throw const AssistantAudioException(
          'No se pudo reproducir el audio. La respuesta sigue disponible por texto.',
        );
      }
    }
  }

  @override
  Future<void> stop() async {
    _version++;
    // Un fallo de un adaptador no debe impedir detener el otro.
    try {
      await Future.wait([
        _speech.cancel().catchError((_) {}),
        _tts.stop().then<void>((_) {}, onError: (_) {}),
      ]).timeout(const Duration(seconds: 2));
    } catch (_) {
      /* No bloquea las consultas por texto. */
    }
    await _releaseFocus();
  }

  Future<void> _releaseFocus() async {
    final held = _ownsFocus;
    _ownsFocus = false;
    if (!held) return;
    try {
      await _session?.setActive(false);
    } catch (_) {
      /* Mantiene disponible el texto. */
    }
  }

  @override
  Future<void> dispose() async {
    _closed = true;
    onInterrupted = null;
    await stop();
    await _interruptions?.cancel();
    await _noisy?.cancel();
  }
}

/// Respeta el límite de TTS de Android y evita leer los marcadores de Markdown.
Iterable<String> assistantSpeechChunks(String text) sync* {
  var remaining = text.replaceAll(RegExp(r'[*#`]+'), '').trim();
  while (remaining.isNotEmpty) {
    var end = remaining.length.clamp(0, 3000);
    if (end < remaining.length) {
      final space = remaining.lastIndexOf(' ', end);
      if (space > 0) end = space;
      if (end > 0 &&
          remaining.codeUnitAt(end - 1) >= 0xD800 &&
          remaining.codeUnitAt(end - 1) <= 0xDBFF) {
        end--;
      }
    }
    yield remaining.substring(0, end).trim();
    remaining = remaining.substring(end).trim();
  }
}
