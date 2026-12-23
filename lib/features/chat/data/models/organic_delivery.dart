import '../../../products/data/models/product_quantity.dart';
import '../../../products/data/models/product_unit.dart';

/// Estado persistido de una entrega de aprovechamiento orgánico (ORG-07).
enum OrganicDeliveryStatus {
  pendiente,
  confirmada,
  cancelada,
  unknown;

  static OrganicDeliveryStatus fromValue(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'pendiente' => OrganicDeliveryStatus.pendiente,
      'confirmada' => OrganicDeliveryStatus.confirmada,
      'cancelada' => OrganicDeliveryStatus.cancelada,
      _ => OrganicDeliveryStatus.unknown,
    };
  }
}

/// Clasificación uniforme de errores de ORG-07 en cliente.
enum OrganicDeliveryErrorKind {
  unavailable,
  unauthorized,
  validation,
  revisionConflict,
  alreadyResolved,
  duplicateKey,
  network,
  unknown,
}

/// Error tipado para operaciones y consultas de entregas orgánicas.
class OrganicDeliveryException implements Exception {
  const OrganicDeliveryException(
    this.message, {
    required this.kind,
    this.code,
    this.preserveRetryKey = false,
  });

  final String message;
  final OrganicDeliveryErrorKind kind;
  final String? code;
  final bool preserveRetryKey;

  @override
  String toString() => message;
}

/// Proyección de una entrega orgánica dentro de una conversación del chat.
/// Completamente aislada de pedidos, reservas, precios y ventas comerciales.
class OrganicDelivery {
  const OrganicDelivery({
    required this.id,
    required this.requestId,
    required this.conversationId,
    required this.productId,
    required this.productName,
    required this.producerId,
    required this.receptorId,
    required this.organicCycle,
    required this.originType,
    this.originMovementId,
    required this.quantity,
    required this.unitRaw,
    this.unit,
    this.observation,
    required this.status,
    this.cancellationReason,
    required this.revision,
    required this.registeredBy,
    this.createdAt,
    this.confirmedBy,
    this.confirmedAt,
    this.cancelledBy,
    this.cancelledAt,
    this.updatedAt,
    this.availableOrganicAfter,
    this.offerActiveAfter,
  });

  final String id;
  final String requestId;
  final String conversationId;
  final String productId;
  final String productName;
  final String producerId;
  final String receptorId;
  final int organicCycle;
  final String originType;
  final int? originMovementId;
  final double quantity;
  final String unitRaw;
  final ProductUnit? unit;
  final String? observation;
  final OrganicDeliveryStatus status;
  final String? cancellationReason;
  final int revision;
  final String registeredBy;
  final DateTime? createdAt;
  final String? confirmedBy;
  final DateTime? confirmedAt;
  final String? cancelledBy;
  final DateTime? cancelledAt;
  final DateTime? updatedAt;
  final double? availableOrganicAfter;
  final bool? offerActiveAfter;

  bool get isPending => status == OrganicDeliveryStatus.pendiente;
  bool get isConfirmed => status == OrganicDeliveryStatus.confirmada;
  bool get isCancelled => status == OrganicDeliveryStatus.cancelada;

  bool canConfirm(String account) => isPending && account == receptorId;

  bool canCancel(String account) =>
      isPending && (account == producerId || account == receptorId);

  String get formattedQuantity {
    final amount = ProductQuantity.format(quantity);
    final label = unit?.symbol ?? unitRaw.trim();
    return label.isEmpty ? amount : '$amount $label';
  }

  String get statusLabel => switch (status) {
    OrganicDeliveryStatus.pendiente => 'Pendiente de confirmación',
    OrganicDeliveryStatus.confirmada => 'Recepción confirmada',
    OrganicDeliveryStatus.cancelada => 'Cancelada',
    OrganicDeliveryStatus.unknown => 'Estado desconocido',
  };

  factory OrganicDelivery.fromMap(Map<String, dynamic> map) {
    final rawUnit = (map['unidad']?.toString() ?? '').trim();
    final rawQuantity = map['cantidad'];
    final quantity = rawQuantity is num && rawQuantity.isFinite
        ? rawQuantity.toDouble()
        : 0.0;
    final rawAvailable = map['disponible_organico'];
    return OrganicDelivery(
      id: map['id_entrega']?.toString() ?? '',
      requestId: map['id_solicitud']?.toString() ?? '',
      conversationId: map['id_conversacion']?.toString() ?? '',
      productId: map['id_producto']?.toString() ?? '',
      productName: (map['producto_nombre']?.toString() ?? 'Lote orgánico')
          .trim(),
      producerId: map['id_productor']?.toString() ?? '',
      receptorId: map['id_receptor']?.toString() ?? '',
      organicCycle: (map['ciclo_organico'] as num?)?.toInt() ?? 0,
      originType: (map['origen_tipo']?.toString() ?? '').trim(),
      originMovementId: (map['id_movimiento_origen'] as num?)?.toInt(),
      quantity: quantity,
      unitRaw: rawUnit,
      unit: ProductUnit.fromValue(rawUnit),
      observation: _trimmedOrNull(map['observacion']),
      status: OrganicDeliveryStatus.fromValue(map['estado']),
      cancellationReason: _trimmedOrNull(map['motivo_cancelacion']),
      revision: (map['revision'] as num?)?.toInt() ?? 1,
      registeredBy: map['registrado_por']?.toString() ?? '',
      createdAt: _parseDate(map['creado_en']),
      confirmedBy: _trimmedOrNull(map['confirmado_por']),
      confirmedAt: _parseDate(map['confirmado_en']),
      cancelledBy: _trimmedOrNull(map['cancelado_por']),
      cancelledAt: _parseDate(map['cancelado_en']),
      updatedAt: _parseDate(map['actualizado_en']),
      availableOrganicAfter: rawAvailable is num && rawAvailable.isFinite
          ? rawAvailable.toDouble()
          : null,
      offerActiveAfter: map['oferta_activa'] is bool
          ? map['oferta_activa'] as bool
          : null,
    );
  }

  static String? _trimmedOrNull(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  static DateTime? _parseDate(Object? value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }
}
