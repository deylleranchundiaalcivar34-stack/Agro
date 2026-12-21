import '../../../products/data/models/product_quantity.dart';
import '../../../products/data/models/product_unit.dart';

/// Contexto persistido de una solicitud de contacto en el servidor.
enum ConsultationContextType {
  commercial,
  organic,
  unknown;

  /// Interpreta `contexto` desde tarjetas/solicitudes.
  /// Un campo ausente o nulo corresponde a filas históricas previas a ORG-04
  /// (`commercial`), pero un valor textual no reconocido se trata como `unknown`
  /// para no habilitar operaciones comerciales por defecto.
  static ConsultationContextType fromCardValue(Object? raw) {
    if (raw == null) return ConsultationContextType.commercial;
    final normalized = raw.toString().trim().toLowerCase();
    if (normalized.isEmpty) return ConsultationContextType.unknown;
    return switch (normalized) {
      'comercial' => ConsultationContextType.commercial,
      'organico' => ConsultationContextType.organic,
      _ => ConsultationContextType.unknown,
    };
  }

  /// Interpreta `contexto` devuelto explícitamente por `agro_contexto_consulta`.
  static ConsultationContextType fromRpcValue(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'comercial' => ConsultationContextType.commercial,
      'organico' => ConsultationContextType.organic,
      _ => ConsultationContextType.unknown,
    };
  }
}

/// Proyección autorizada de `agro_contexto_consulta(p_solicitud uuid)`.
class ConsultationContext {
  const ConsultationContext({
    required this.requestId,
    required this.conversationId,
    required this.productId,
    required this.contextType,
    required this.requestStatus,
    required this.productName,
    required this.requestedQuantity,
    required this.canWrite,
    required this.allowsCommercialOperations,
    required this.allowsOrganicDelivery,
    this.rawContext,
    this.organicCycle,
    this.unit,
    this.rawUnit,
    this.offerAvailable,
    this.availableOrganic,
  });

  final String requestId;
  final String conversationId;
  final String productId;
  final ConsultationContextType contextType;
  final String? rawContext;
  final int? organicCycle;
  final String requestStatus;
  final String productName;
  final ProductUnit? unit;
  final String? rawUnit;
  final double requestedQuantity;
  final bool? offerAvailable;
  final double? availableOrganic;
  final bool canWrite;
  final bool allowsCommercialOperations;
  final bool allowsOrganicDelivery;

  bool get isCommercial => contextType == ConsultationContextType.commercial;
  bool get isOrganic => contextType == ConsultationContextType.organic;
  bool get isUnknownContext => contextType == ConsultationContextType.unknown;
  bool get isPending => requestStatus == 'pendiente';
  bool get isAccepted => requestStatus == 'aceptada';
  bool get isRejected => requestStatus == 'rechazada';
  bool get isOfferWithdrawnOrUnavailable =>
      isOrganic && offerAvailable == false;

  String get formattedRequestedQuantity =>
      ProductQuantity.format(requestedQuantity);

  String? get formattedAvailableOrganic => availableOrganic == null
      ? null
      : ProductQuantity.format(availableOrganic!);

  factory ConsultationContext.fromMap(Map<String, dynamic> map) {
    final rawContext = map['contexto']?.toString().trim();
    final contextType = ConsultationContextType.fromRpcValue(rawContext);
    final rawUnit = map['unidad']?.toString().trim();
    final status = (map['estado_solicitud']?.toString() ?? 'pendiente').trim();
    final rawRequested = map['cantidad_solicitada'];
    final rawAvailable = map['disponible_organico'];
    final offerAvailable = map['oferta_disponible'] is bool
        ? map['oferta_disponible'] as bool
        : null;

    // Si el contexto es desconocido, nunca se habilitan operaciones comerciales ni entregas.
    final allowsCommercial =
        contextType == ConsultationContextType.commercial &&
        map['permite_operaciones_comerciales'] == true;
    final allowsDelivery =
        contextType == ConsultationContextType.organic &&
        status == 'aceptada' &&
        offerAvailable == true &&
        map['permite_entrega_organica'] == true;

    return ConsultationContext(
      requestId: map['id_solicitud']?.toString() ?? '',
      conversationId: map['id_conversacion']?.toString() ?? '',
      productId: map['id_producto']?.toString() ?? '',
      contextType: contextType,
      rawContext: rawContext == null || rawContext.isEmpty ? null : rawContext,
      organicCycle: (map['ciclo_organico'] as num?)?.toInt(),
      requestStatus: status,
      productName: (map['producto_nombre']?.toString() ?? 'Producto').trim(),
      unit: ProductUnit.fromValue(rawUnit),
      rawUnit: rawUnit == null || rawUnit.isEmpty ? null : rawUnit,
      requestedQuantity:
          rawRequested is num && rawRequested.isFinite
              ? rawRequested.toDouble()
              : 0.0,
      offerAvailable: offerAvailable,
      availableOrganic:
          rawAvailable is num && rawAvailable.isFinite
              ? rawAvailable.toDouble()
              : null,
      canWrite: map['puede_escribir'] == true,
      allowsCommercialOperations: allowsCommercial,
      allowsOrganicDelivery: allowsDelivery,
    );
  }
}
