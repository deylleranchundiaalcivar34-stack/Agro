import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/assistant_audio.dart';

class AssistantVoiceController extends ChangeNotifier {
  AssistantVoiceController(this.audio) {
    audio.onInterrupted = () => unawaited(
      interrupt(
        note:
            'Audio interrumpido. Pulsa el micrófono o escuchar para continuar.',
      ),
    );
  }
  final AssistantAudio audio;
  bool listening = false, preparing = false, permissionDenied = false;
  String? speakingText, note;
  int _version = 0;
  bool _disposed = false;
  bool _current(int version) => !_disposed && version == _version;

  Future<void> dictate(ValueChanged<String> onText) async {
    if (preparing || listening || _disposed) return;
    final version = _version + 1;
    await interrupt();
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
            note = 'Dictado listo. Revisa el texto antes de enviarlo.';
            notifyListeners();
          }
        },
        onError: (error) {
          if (_current(version)) {
            unawaited(
              interrupt(note: error.message, permission: error.permission),
            );
          }
        },
      );
      if (_current(version) && preparing) {
        preparing = false;
        listening = true;
        note = 'Escuchando en español… Pulsa detener al terminar.';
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

  Future<void> read(String text) async {
    if (_disposed) return;
    if (speakingText == text) {
      await interrupt();
      return;
    }
    final version = _version + 1;
    await interrupt();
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
        await interrupt(note: message);
      }
    }
  }

  Future<void> interrupt({String? note, bool permission = false}) async {
    _version++;
    listening = preparing = false;
    speakingText = null;
    this.note = note;
    permissionDenied = permission;
    if (!_disposed) notifyListeners();
    await audio.stop();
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
    unawaited(audio.dispose());
    super.dispose();
  }
}
