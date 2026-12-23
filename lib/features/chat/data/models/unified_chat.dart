import 'chat_message.dart';
import 'contact_request.dart';

/// El esquema vigente ya admite el contrato nuevo; puede desactivarse para diagnostico.
const unifiedChatEnabled = bool.fromEnvironment(
  'AGRO_UNIFIED_CHAT_ENABLED',
  defaultValue: true,
);

/// Activa la compra a precio publicado después de instalar COMP-01.
const comp01Enabled =
    unifiedChatEnabled &&
    bool.fromEnvironment('AGRO_COMP01_ENABLED', defaultValue: true);

/// Activa únicamente las propuestas desde solicitudes aceptadas.
const neg01Enabled =
    unifiedChatEnabled &&
    bool.fromEnvironment('AGRO_NEG01_ENABLED', defaultValue: true);

/// Activa la integración de pedidos en el cliente. El permiso vive en el servidor.
const ped01Enabled = bool.fromEnvironment('AGRO_PED01_ENABLED');

/// Identidad y resumen de la conversación, independientes del producto.
class UnifiedChat {
  const UnifiedChat({
    required this.firstUser,
    required this.secondUser,
    required this.historicalIds,
    required this.canWrite,
    this.unread = 0,
    this.pending = 0,
    this.hasCommercialRequests = false,
    this.hasOrganicRequests = false,
    this.hasUnknownContextRequests = false,
  });

  final String firstUser;
  final String secondUser;
  final List<String> historicalIds;
  final bool canWrite;
  final int unread;
  final int pending;
  final bool hasCommercialRequests;
  final bool hasOrganicRequests;
  final bool hasUnknownContextRequests;

  bool get hasMixedContexts => hasCommercialRequests && hasOrganicRequests;
  bool get isOrganicOnly =>
      hasOrganicRequests && !hasCommercialRequests && !hasUnknownContextRequests;
  bool get allowsCommercialOperations => hasCommercialRequests;

  String participantFor(String user) => switch (user) {
    _ when user == firstUser => secondUser,
    _ when user == secondUser => firstUser,
    _ => '',
  };
}

/// Conserva los mensajes por UUID y oculta solo la copia histórica inequívoca.
List<ChatMessage> unifyMessages(
  Iterable<ChatMessage> messages,
  Iterable<ContactRequest> requests,
) {
  final byId = {for (final message in messages) message.id: message};
  for (final request in requests) {
    final respondedAt = request.respondedAt;
    if (request.historicalChatId == null ||
        respondedAt == null ||
        !request.isAccepted) {
      continue;
    }
    final copies = byId.values
        .where(
          (message) =>
              message.chatId == request.historicalChatId &&
              message.senderId == request.buyerId &&
              message.contentType == 'texto' &&
              message.content == request.initialMessage &&
              message.sentAt.isAtSameMomentAs(respondedAt),
        )
        .take(2)
        .toList();
    if (copies.length == 1) byId.remove(copies.single.id);
  }
  return byId.values.toList()..sort((a, b) {
    final order = a.sentAt.compareTo(b.sentAt);
    return order == 0 ? a.id.compareTo(b.id) : order;
  });
}

/// Calcula la lectura por hilo para evitar marcar otros historiales por error.
Map<String, DateTime> latestIncomingByThread(
  Iterable<ChatMessage> messages,
  String user,
) {
  final result = <String, DateTime>{};
  for (final message in messages) {
    if (message.senderId == user) continue;
    final last = result[message.chatId];
    if (last == null || message.sentAt.isAfter(last)) {
      result[message.chatId] = message.sentAt;
    }
  }
  return result;
}

/// Instantánea coherente para la presentación de la sala.
class UnifiedChatSnapshot {
  const UnifiedChatSnapshot({
    required this.messages,
    required this.requests,
    required this.participantReads,
    required this.canWrite,
  });

  final List<ChatMessage> messages;
  final List<ContactRequest> requests;
  final Map<String, DateTime> participantReads;
  final bool canWrite;
}
