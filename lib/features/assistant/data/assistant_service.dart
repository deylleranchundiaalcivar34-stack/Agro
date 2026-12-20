import 'package:supabase_flutter/supabase_flutter.dart';

import 'assistant_reply.dart';

typedef AssistantNavigationRead = Future<List<Map<String, dynamic>>> Function(
  AssistantTargetKind kind,
  List<String> ids,
);

typedef AssistantTransport = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> body,
);

/// Servicio de texto independiente del reconocimiento de fotografías.
class AssistantService {
  AssistantService({
    AssistantTransport? transport,
    String? Function()? account,
    AssistantNavigationRead? navigationRead,
  }) : _transport = transport ?? _invoke,
       _navigationRead = navigationRead ?? _readNavigation,
       _account =
           account ?? (() => Supabase.instance.client.auth.currentUser?.id);
  final AssistantTransport _transport;
  final String? Function() _account;
  final AssistantNavigationRead _navigationRead;

  static Future<List<Map<String, dynamic>>> _readNavigation(
    AssistantTargetKind kind,
    List<String> ids,
  ) async {
    final producer = kind == AssistantTargetKind.producer;
    final rows = await Supabase.instance.client
        .from(producer ? 'ubicaciones_productores_publicas' : 'productos')
        .select(
          producer
              ? 'id_productor'
              : 'id_producto,id_productor,estado_publicacion',
        )
        .inFilter(producer ? 'id_productor' : 'id_producto', ids)
        .timeout(const Duration(seconds: 8));
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<String> destination(
    AssistantTarget target, {
    required String owner,
    required String role,
  }) async {
    if (_account() != owner || !['producer', 'buyer'].contains(role))
      throw StateError('La sesión cambió.');
    if (target.kind == AssistantTargetKind.section) {
      if (!AssistantTarget.sections.containsKey(target.recordId) ||
          (['journeys', 'inventory'].contains(target.recordId) &&
              role != 'producer'))
        throw StateError('Acceso no autorizado.');
      return target.location(const []);
    }
    final ids = target.kind == AssistantTargetKind.catalogue
        ? target.ids
        : [target.recordId ?? ''];
    if (ids.isEmpty ||
        ids.length > 8 ||
        !ids.every(isAssistantRecordId) ||
        (target.own && role != 'producer')) {
      throw StateError('El acceso solicitado no es válido.');
    }
    final rows = await _navigationRead(target.kind, ids);
    if (_account() != owner) throw StateError('La sesión cambió.');
    final allowed = <String>{};
    for (final row in rows) {
      if (target.kind == AssistantTargetKind.producer) {
        if (ids.contains(row['id_productor']))
          allowed.add(row['id_productor'] as String);
      } else if (ids.contains(row['id_producto']) &&
          (target.own
              ? role == 'producer' && row['id_productor'] == owner
              : row['estado_publicacion'] == true ||
                    (role == 'producer' &&
                        row['id_productor'] == owner &&
                        target.kind == AssistantTargetKind.product))) {
        allowed.add(row['id_producto'] as String);
      }
    }
    final current = ids.where(allowed.contains).toSet().toList();
    if (current.isEmpty)
      throw StateError('Este contenido ya no está disponible para tu cuenta.');
    return target.location(current);
  }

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
  }) async => (await query(
    owner: owner,
    role: role,
    question: question,
    history: history,
    zone: zone,
  )).text;

  Future<AssistantReply> query({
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
    return AssistantReply.fromMap(result, owner: owner, role: role);
  }
}
