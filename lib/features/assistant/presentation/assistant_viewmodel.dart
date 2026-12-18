import 'package:flutter/foundation.dart';

import '../data/assistant_service.dart';
import '../data/assistant_reply.dart';

class AssistantMessage {
  const AssistantMessage(this.text, {required this.user, this.reply});
  final String text;
  final bool user;
  final AssistantReply? reply;
}

class AssistantViewModel extends ChangeNotifier {
  AssistantViewModel(
    this.service, {
    required this.owner,
    required this.role,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  final AssistantService service;
  final String owner, role;
  final DateTime Function() _clock;
  final List<AssistantMessage> _messages = [];
  List<AssistantMessage> get messages => List.unmodifiable(_messages);
  bool busy = false, _disposed = false;
  String? error;
  DateTime? _last;
  int _version = 0;
  Duration get waitBeforeNextQuery {
    if (_last == null) return Duration.zero;
    final remaining = const Duration(seconds: 5) - _clock().difference(_last!);
    return remaining.isNegative ? Duration.zero : remaining;
  }

  void clear() {
    _version++;
    _messages.clear();
    error = null;
    notifyListeners();
  }

  Future<void> send(String question, {Map<String, double>? zone}) async {
    if (busy || _disposed) return;
    error = null;
    if (question.trim().isEmpty || question.length > 1200) {
      error = 'Escribe una consulta de hasta 1200 caracteres.';
      notifyListeners();
      return;
    }
    if (_last != null &&
        _clock().difference(_last!) < const Duration(seconds: 5)) {
      error = 'Espera unos segundos antes de otra consulta.';
      notifyListeners();
      return;
    }
    _last = _clock();
    busy = true;
    final version = _version;
    final history = _messages
        .skip((_messages.length - 8).clamp(0, _messages.length))
        .map(
          (m) => {
            'role': m.user ? 'user' : 'assistant',
            'text': m.text.length > 1600 ? m.text.substring(0, 1600) : m.text,
          },
        )
        .toList();
    _messages.add(AssistantMessage(question.trim(), user: true));
    notifyListeners();
    try {
      final answer = await service.query(
        owner: owner,
        role: role,
        question: question,
        history: history,
        zone: zone,
      );
      if (!_disposed && version == _version)
        _messages.add(
          AssistantMessage(answer.text, user: false, reply: answer),
        );
    } catch (e) {
      if (!_disposed && version == _version) {
        _messages.removeLast();
        error = e is StateError
            ? e.message.toString()
            : 'No se pudo consultar. Revisa la conexión e intenta de nuevo.';
      }
    } finally {
      busy = false;
      if (!_disposed) {
        if (_messages.length > 20)
          _messages.removeRange(0, _messages.length - 20);
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _version++;
    _messages.clear();
    super.dispose();
  }
}
