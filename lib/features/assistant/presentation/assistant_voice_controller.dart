import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/assistant_audio.dart';

class AssistantVoiceController extends ChangeNotifier {
  AssistantVoiceController(
    this.audio, {
    this.handsFreePause = const Duration(milliseconds: 500),
  }) {
    audio.onInterrupted = () => unawaited(
      interrupt(
        note:
            'Audio interrumpido. Pulsa el micrófono o escuchar para continuar.',
      ),
    );
  }
  final AssistantAudio audio;
  final Duration handsFreePause;
  bool handsFree = false;
  int _handsFreeVersion = 0;
  Timer? _turnTimer;
  Future<String?> Function(String, bool Function())? _askHandsFree;
  ValueChanged<String>? _handsFreeTranscript;
  bool listening = false, preparing = false, permissionDenied = false;
  String? speakingText, note;
  int _version = 0;
  bool _disposed = false;
  bool _current(int version) => !_disposed && version == _version;

  Future<void> dictate(ValueChanged<String> onText) => _dictate(onText);

  Future<void> _dictate(
    ValueChanged<String> onText, {
    VoidCallback? onFinal,
    VoidCallback? onSilence,
  }) async {
    if (preparing || listening || _disposed) return;
    final version = _version + 1;
    await (onFinal == null ? interrupt() : _stopAudio());
    if (!_current(version)) return;
    preparing = true;
    note = null;
    permissionDenied = false;
    notifyListeners();
    try {
      await audio.dictate(
        onText: (text) {
          if (_current(version)) onText(text);
        },
        onDone: () {
          // Los últimos resultados pueden llegar después del estado "done".
          if (_current(version)) {
            listening = false;
            preparing = false;
            note = handsFree
                ? 'Manos libres · Procesando tu consulta…'
                : 'Dictado listo. Revisa el texto antes de enviarlo.';
            notifyListeners();
            onFinal?.call();
          }
        },
        onError: (error) {
          if (_current(version)) {
            if (error.noSpeech && onSilence != null) {
              onSilence();
              return;
            }
            unawaited(
              interrupt(note: error.message, permission: error.permission),
            );
          }
        },
      );
      if (_current(version) && preparing) {
        preparing = false;
        listening = true;
        note = handsFree
            ? 'Manos libres · Escuchando en español…'
            : 'Escuchando en español… Pulsa detener al terminar.';
        notifyListeners();
      }
    } catch (error) {
      if (_current(version)) {
        await interrupt(
          note: error is AssistantAudioException
              ? error.message
              : 'Dictado no disponible. Puedes continuar por texto.',
          permission: error is AssistantAudioException && error.permission,
        );
      }
    }
  }

  Future<void> finishDictation() async {
    if (!listening) return;
    try {
      await audio.finishDictation();
    } catch (_) {
      await interrupt(
        note: 'Dictado detenido. Revisa el texto antes de enviarlo.',
      );
    }
  }

  Future<void> read(String text) => _read(text);

  Future<void> _read(String text, {bool handsFreeTurn = false}) async {
    if (_disposed) return;
    if (speakingText == text) {
      await interrupt();
      return;
    }
    final version = _version + 1;
    await (handsFreeTurn ? _stopAudio() : interrupt());
    if (!_current(version)) return;
    speakingText = text;
    notifyListeners();
    try {
      await audio.read(text);
    } catch (error) {
      if (_current(version)) {
        note = error is AssistantAudioException
            ? error.message
            : 'Audio no disponible. La respuesta sigue disponible por texto.';
      }
    } finally {
      if (_current(version)) {
        final message = note;
        await (handsFreeTurn && message == null
            ? _stopAudio()
            : interrupt(note: message));
      }
    }
  }

  Future<void> interrupt({String? note, bool permission = false}) async {
    handsFree = false;
    _handsFreeVersion++;
    _turnTimer?.cancel();
    _askHandsFree = null;
    _handsFreeTranscript = null;
    await _stopAudio(note: note, permission: permission);
  }

  Future<void> _stopAudio({String? note, bool permission = false}) async {
    _version++;
    listening = preparing = false;
    speakingText = null;
    this.note = note;
    permissionDenied = permission;
    if (!_disposed) notifyListeners();
    await audio.stop();
  }

  bool _activeHandsFree(int version) =>
      !_disposed && handsFree && version == _handsFreeVersion;

  Future<void> startHandsFree({
    required ValueChanged<String> onTranscript,
    required Future<String?> Function(String, bool Function()) onQuestion,
  }) async {
    final version = _handsFreeVersion + 1;
    await interrupt();
    if (_disposed || version != _handsFreeVersion) return;
    handsFree = true;
    _askHandsFree = onQuestion;
    _handsFreeTranscript = onTranscript;
    await _listenHandsFree(version);
  }

  Future<void> _listenHandsFree(int version) async {
    if (!_activeHandsFree(version)) return;
    var words = '';
    var submitting = false;
    void finalize() {
      if (!_activeHandsFree(version) || submitting) return;
      _turnTimer?.cancel();
      // Recoge el último resultado, que puede llegar después de "done".
      _turnTimer = Timer(handsFreePause, () {
        submitting = true;
        unawaited(_answerHandsFree(version, words.trim()));
      });
    }

    await _dictate(
      (text) {
        if (!_activeHandsFree(version) || submitting) return;
        words = text;
        _handsFreeTranscript?.call(text);
        if (_turnTimer?.isActive == true) finalize();
      },
      onFinal: finalize,
      onSilence: () {
        if (!_activeHandsFree(version) || submitting) return;
        submitting = true;
        unawaited(_waitForHandsFree(version));
      },
    );
  }

  Future<void> _waitForHandsFree(int version) async {
    _turnTimer?.cancel();
    await _stopAudio(note: 'Manos libres · Esperando tu consulta…');
    if (!_activeHandsFree(version)) return;
    _turnTimer = Timer(
      handsFreePause,
      () => unawaited(_listenHandsFree(version)),
    );
  }

  Future<void> _answerHandsFree(int version, String question) async {
    if (!_activeHandsFree(version)) return;
    if (question.isEmpty) {
      await _waitForHandsFree(version);
      return;
    }
    if (question.length > 1200) {
      await interrupt(
        note: 'Consulta demasiado extensa. Revisa el texto antes de enviarlo.',
      );
      return;
    }
    // Invalida resultados tardíos y cierra el micrófono ANTES de consultar o hablar.
    await _stopAudio(note: 'Manos libres · Consultando…');
    if (!_activeHandsFree(version)) return;
    try {
      final answer = await _askHandsFree!(
        question,
        () => _activeHandsFree(version),
      );
      if (!_activeHandsFree(version)) return;
      if (answer == null) {
        await interrupt(
          note:
              'Manos libres detenido. Revisa la consulta y vuelve a intentar.',
        );
        return;
      }
      await _read(answer, handsFreeTurn: true);
      if (!_activeHandsFree(version)) return;
      // Deja terminar el audio antes de volver a abrir el micrófono.
      _turnTimer = Timer(
        handsFreePause,
        () => unawaited(_listenHandsFree(version)),
      );
    } catch (_) {
      if (_activeHandsFree(version)) {
        await interrupt(
          note: 'No se pudo continuar. Puedes consultar por texto.',
        );
      }
    }
  }

  void textEdited() {
    if (listening || preparing || speakingText != null) {
      unawaited(interrupt());
    } else {
      _version++;
      note = null;
      permissionDenied = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _version++;
    handsFree = false;
    _handsFreeVersion++;
    _turnTimer?.cancel();
    _askHandsFree = null;
    _handsFreeTranscript = null;
    unawaited(audio.dispose());
    super.dispose();
  }
}
