import 'consultation_context.dart';

/// Representa una solicitud de contacto y su estado.
class ContactRequest {
  const ContactRequest({
    required this.id,
    required this.productId,
    required this.buyerId,
    required this.productName,
    required this.buyerName,
    required this.productUnit,
    required this.quantity,
    required this.initialMessage,
    required this.status,
    required this.createdAt,
    this.chatId,
    this.historicalChatId,
    this.recipientId,
    this.respondedAt,
    this.photoUrl,
    this.isUnified = false,
    this.contextType = ConsultationContextType.commercial,
    this.rawContext,
    this.organicCycle,
  });

  final String id;
  final String productId;
  final String buyerId;
  final String productName;
  final String buyerName;
  final String? productUnit;
  final double quantity;
  final String initialMessage;
  final String status;
  final DateTime? createdAt;
  final String? chatId;
  final String? historicalChatId;
  final String? recipientId;
  final DateTime? respondedAt;
  final String? photoUrl;
  final bool isUnified;
  final ConsultationContextType contextType;
  final String? rawContext;
  final int? organicCycle;

  bool get isPending => status == 'pendiente';
  bool get isAccepted => status == 'aceptada';
  bool get isRejected => status == 'rechazada';
  bool get isCommercial => contextType == ConsultationContextType.commercial;
  bool get isOrganic => contextType == ConsultationContextType.organic;
  bool get isUnknownContext => contextType == ConsultationContextType.unknown;

  /// Solo un contexto comercial explícito o histórico (columna aún ausente) habilita comercio.
  bool get allowsCommercialOperations => isCommercial;
  bool canRespond(String userId) =>
      isPending &&
      (isUnified || recipientId != null
          ? recipientId == userId
          : buyerId != userId);

  factory ContactRequest.fromMap(Map<String, dynamic> map) {
    final product = map['producto'] as Map<String, dynamic>? ?? const {};
    final buyer = map['comprador'] as Map<String, dynamic>? ?? const {};
    final name = (buyer['nombre_publico'] as String? ?? '').trim();
    final rawContext = map['contexto']?.toString().trim();

    return ContactRequest(
      id: map['id_solicitud'] as String? ?? '',
      productId: map['id_producto'] as String? ?? '',
      buyerId: map['id_comprador'] as String? ?? '',
      productName:
          (map['producto_nombre_contacto'] ?? product['nombre_producto'])
              as String? ??
          'Producto',
      buyerName: name.isEmpty ? 'Comprador de Agro+' : name,
      productUnit:
          (map['unidad_contacto'] ?? product['unidad_medida']) as String?,
      quantity: (map['cantidad_solicitada'] as num?)?.toDouble() ?? 0,
      initialMessage: map['mensaje_inicial'] as String? ?? '',
      status: map['estado_solicitud'] as String? ?? 'pendiente',
      createdAt: map['created_at'] == null
          ? null
          : DateTime.tryParse(map['created_at'] as String),
      chatId: (map['id_conversacion'] ?? map['id_chat']) as String?,
      historicalChatId: map['id_chat_historico'] as String?,
      recipientId: map['id_destinatario'] as String?,
      respondedAt: DateTime.tryParse(map['responded_at'] as String? ?? ''),
      photoUrl: map['foto_url'] as String?,
      isUnified: map['id_conversacion'] != null,
      contextType: ConsultationContextType.fromCardValue(map['contexto']),
      rawContext: rawContext == null || rawContext.isEmpty ? null : rawContext,
      organicCycle: (map['ciclo_organico'] as num?)?.toInt(),
    );
  }

  static String buildOrganicInitialMessage({
    required String productName,
    required double quantity,
    String? unit,
  }) {
    final formattedQuantity = quantity == quantity.roundToDouble()
        ? quantity.toStringAsFixed(0)
        : quantity.toString();
    final quantityWithUnit = [
      formattedQuantity,
      unit?.trim(),
    ].whereType<String>().where((part) => part.isNotEmpty).join(' ');

    return 'Hola, me interesa aprovechar $quantityWithUnit de $productName. '
        '¿Podrías indicarme disponibilidad y cómo coordinar el retiro?';
  }

  static String buildInitialMessage({
    required String productName,
    required double quantity,
    String? unit,
  }) {
    final formattedQuantity = quantity == quantity.roundToDouble()
        ? quantity.toStringAsFixed(0)
        : quantity.toString();
    final quantityWithUnit = [
      formattedQuantity,
      unit?.trim(),
    ].whereType<String>().where((part) => part.isNotEmpty).join(' ');

    return 'Hola, me interesa adquirir $quantityWithUnit de $productName. '
        '¿Podrías indicarme el precio y cómo coordinamos la entrega?';
  }
}
