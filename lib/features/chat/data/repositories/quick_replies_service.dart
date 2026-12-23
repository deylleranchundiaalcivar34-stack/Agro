import 'package:supabase_flutter/supabase_flutter.dart';

typedef QuickRepliesTransport = Future<dynamic> Function(
  Map<String, dynamic> body,
);

/// Redacción bajo demanda; no conoce ni invoca operaciones comerciales.
class QuickRepliesService {
  QuickRepliesService({
    QuickRepliesTransport? transport,
    String? Function()? account,
  }) : _transport = transport ?? _invoke,
       _account =
           account ?? (() => Supabase.instance.client.auth.currentUser?.id);
  final QuickRepliesTransport _transport;
  final String? Function() _account;

  static Future<dynamic> _invoke(Map<String, dynamic> body) async =>
      (await Supabase.instance.client.functions
              .invoke('agro-assistant', body: body)
              .timeout(const Duration(seconds: 35)))
          .data;

  Future<List<String>> suggest({
    required String owner,
    required String role,
    required String chatId,
    String? requestId,
  }) async {
    if (_account() != owner || !['producer', 'buyer'].contains(role)) {
      throw StateError('Sesión no autorizada.');
    }
    final data = await _transport({
      'operation': 'chat_quick_replies',
      'role': role,
      'chatId': chatId,
      if (requestId != null) 'requestId': requestId,
    });
    if (_account() != owner) throw StateError('La sesión cambió.');
    final values = data is Map ? data['suggestions'] : null;
    if (values is! List) throw StateError('Sugerencias no disponibles.');
    final result = values
        .whereType<String>()
        .where((s) => s.isNotEmpty && s.length <= 120)
        .toSet()
        .take(3)
        .toList();
    if (result.isEmpty) throw StateError('Sugerencias no disponibles.');
    return result;
  }
}
