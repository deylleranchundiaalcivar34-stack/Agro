import 'package:supabase_flutter/supabase_flutter.dart';

typedef AssistantTransport = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> body,
);

/// Servicio de texto independiente del reconocimiento de fotografías.
class AssistantService {
  AssistantService({AssistantTransport? transport, String? Function()? account})
    : _transport = transport ?? _invoke,
      _account =
          account ?? (() => Supabase.instance.client.auth.currentUser?.id);
  final AssistantTransport _transport;
  final String? Function() _account;

  static Future<Map<String, dynamic>> _invoke(Map<String, dynamic> body) async {
    try {
      final result = await Supabase.instance.client.functions
          .invoke('agro-assistant', body: body)
          .timeout(const Duration(seconds: 40));
      if (result.status != 200 || result.data is! Map)
        throw StateError('Respuesta no disponible.');
      return Map<String, dynamic>.from(result.data as Map);
    } on FunctionException catch (error) {
      throw StateError(switch (error.status) {
        401 => 'Vuelve a iniciar sesión para consultar.',
        403 => 'Esta cuenta no puede utilizar el asistente.',
        400 || 413 => 'La consulta es demasiado extensa o inválida. Borra la conversación y prueba con menos texto.',
        429 => 'Límite de consultas alcanzado. Intenta más tarde.',
        _ => 'Asistente pendiente de habilitación o sin conexión. Intenta más tarde.',
      });
    }
  }

  Future<String> ask({
    required String owner,
    required String role,
    required String question,
    required List<Map<String, String>> history,
    Map<String, double>? zone,
  }) async {
    if (_account() != owner) throw StateError('La sesión cambió.');
    if (!['producer', 'buyer'].contains(role) ||
        question.trim().isEmpty ||
        question.length > 1200)
      throw StateError('Escribe una consulta de hasta 1200 caracteres.');
    final result = await _transport({
      'question': question.trim(),
      'role': role,
      'history': history,
      if (zone != null) 'zone': zone,
    });
    if (_account() != owner) throw StateError('La sesión cambió.');
    final answer = result['answer'];
    if (answer is! String || answer.trim().isEmpty || answer.length > 6000)
      throw StateError('No se obtuvo una respuesta válida.');
    return answer.trim();
  }
}
