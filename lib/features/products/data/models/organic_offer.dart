import 'product_quantity.dart';
import 'product_unit.dart';

/// Activa las ofertas y consultas de aprovechamiento orgánico (ORG-03 / ORG-04).
/// Permanece desactivado por defecto hasta completar la instalación en Supabase.
const organicOffersEnabled = bool.fromEnvironment(
  'AGRO_ORGANIC_OFFERS_ENABLED',
);

/// Activa las entregas de aprovechamiento orgánico en el chat (ORG-07).
/// Requiere también el backend ORG-07 habilitado y `AGRO_ORGANIC_OFFERS_ENABLED`.
const organicDeliveriesEnabled =
    organicOffersEnabled &&
    bool.fromEnvironment('AGRO_ORGANIC_DELIVERIES_ENABLED');

/// Origen validado del saldo orgánico en el servidor.
enum OrganicAvailabilityOrigin {
  conciliacion,
  destinoOrganico,
  unknown;

  static OrganicAvailabilityOrigin? fromValue(Object? value) {
    final normalized = value?.toString().trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    return switch (normalized) {
      'conciliacion' => OrganicAvailabilityOrigin.conciliacion,
      'destino_organico' => OrganicAvailabilityOrigin.destinoOrganico,
      _ => OrganicAvailabilityOrigin.unknown,
    };
  }
}

/// Motivo por el cual un lote orgánico no puede ofrecerse o requiere acción previa.
enum OrganicAvailabilityReason {
  requiereConciliacion,
  sinOrigen,
  datosInvalidos,
  compromisos,
  libroInconsistente,
  faseInvalida,
  agotado,
  unknown;

  static OrganicAvailabilityReason? fromValue(Object? value) {
    final normalized = value?.toString().trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    return switch (normalized) {
      'requiere_conciliacion' => OrganicAvailabilityReason.requiereConciliacion,
      'sin_origen' => OrganicAvailabilityReason.sinOrigen,
      'datos_invalidos' => OrganicAvailabilityReason.datosInvalidos,
      'compromisos' => OrganicAvailabilityReason.compromisos,
      'libro_inconsistente' => OrganicAvailabilityReason.libroInconsistente,
      'fase_invalida' => OrganicAvailabilityReason.faseInvalida,
      'agotado' => OrganicAvailabilityReason.agotado,
      _ => OrganicAvailabilityReason.unknown,
    };
  }
}

/// Clasificación de errores de las RPC y repositorios orgánicos.
enum OrganicErrorKind {
  unavailable,
  unauthorized,
  validation,
  revisionConflict,
  duplicateCycle,
  network,
  unknown,
}

/// Error tipado para distinguir RPC no desplegada, permisos, concurrencia y red.
class OrganicOfferException implements Exception {
  const OrganicOfferException(
    this.message, {
    required this.kind,
    this.code,
    this.preserveRetryKey = false,
  });

  final String message;
  final OrganicErrorKind kind;
  final String? code;
  final bool preserveRetryKey;

  bool get isUnavailable => kind == OrganicErrorKind.unavailable;
  bool get isUnauthorized => kind == OrganicErrorKind.unauthorized;
  bool get isRevisionConflict => kind == OrganicErrorKind.revisionConflict;
  bool get isDuplicateCycle => kind == OrganicErrorKind.duplicateCycle;
  bool get isNetwork => kind == OrganicErrorKind.network;

  @override
  String toString() => message;
}

/// Proyección pública de `agro_listar_ofertas_organicas`.
/// Excluye intencionalmente precio, titular, dirección exacta y coordenadas.
class OrganicOffer {
  const OrganicOffer({
    required this.productId,
    required this.name,
    required this.quantity,
    this.photoUrl,
    this.unit,
    this.rawUnit,
    this.zone,
  });

  final String productId;
  final String name;
  final String? photoUrl;
  final double quantity;
  final ProductUnit? unit;
  final String? rawUnit;
  final String? zone;

  String get formattedQuantity => ProductQuantity.format(quantity);

  String get quantityWithUnit {
    final symbol = unit?.symbol ?? rawUnit?.trim();
    return symbol == null || symbol.isEmpty
        ? formattedQuantity
        : '$formattedQuantity $symbol';
  }

  String? get displayZone {
    final trimmed = zone?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  factory OrganicOffer.fromMap(Map<String, dynamic> map) {
    final rawUnit = map['unidad']?.toString().trim();
    final photo = map['fotografia']?.toString().trim();
    final zone = map['zona']?.toString().trim();
    final rawQuantity = map['cantidad'];
    final parsedQuantity =
        rawQuantity is num && rawQuantity.isFinite ? rawQuantity.toDouble() : 0.0;
    return OrganicOffer(
      productId: map['id_producto']?.toString() ?? '',
      name: (map['nombre']?.toString() ?? '').trim(),
      photoUrl: photo == null || photo.isEmpty ? null : photo,
      quantity: parsedQuantity,
      unit: ProductUnit.fromValue(rawUnit),
      rawUnit: rawUnit == null || rawUnit.isEmpty ? null : rawUnit,
      zone: zone == null || zone.isEmpty ? null : zone,
    );
  }
}

/// Estado y recibo devuelto por las RPC privadas del titular (ORG-03).
class OrganicAvailability {
  const OrganicAvailability({
    required this.productId,
    required this.registered,
    required this.revision,
    required this.active,
    required this.visible,
    this.unit,
    this.rawUnit,
    this.available,
    this.origin,
    this.movementId,
    this.reason,
    this.rawReason,
  });

  final String productId;
  final ProductUnit? unit;
  final String? rawUnit;
  final double? available;
  final double registered;
  final OrganicAvailabilityOrigin? origin;
  final int? movementId;
  final OrganicAvailabilityReason? reason;
  final String? rawReason;
  final int revision;
  final bool active;
  final bool visible;

  bool get isOffered => active;
  bool get isPrivate => !active;
  bool get requiresReconciliation =>
      reason == OrganicAvailabilityReason.requiereConciliacion;
  bool get hasAvailableBalance => available != null && available! > 0;
  bool get canOffer => !active && reason == null && hasAvailableBalance;
  bool get canWithdraw => active;

  String get formattedAvailable =>
      available == null ? 'Sin acreditar' : ProductQuantity.format(available!);

  String get availableWithUnit {
    if (available == null) return 'Sin acreditar';
    final symbol = unit?.symbol ?? rawUnit?.trim();
    final qty = ProductQuantity.format(available!);
    return symbol == null || symbol.isEmpty ? qty : '$qty $symbol';
  }

  String? get reasonLabel => switch (reason) {
    OrganicAvailabilityReason.requiereConciliacion =>
      'Requiere confirmar existencia física antes de ofrecer.',
    OrganicAvailabilityReason.sinOrigen =>
      'Lote sin origen acreditado en inventario.',
    OrganicAvailabilityReason.datosInvalidos =>
      'Unidad o cantidad no válida para oferta orgánica.',
    OrganicAvailabilityReason.compromisos =>
      'Existen pedidos o reservas abiertos sobre este producto.',
    OrganicAvailabilityReason.libroInconsistente =>
      'El historial de inventario requiere revisión.',
    OrganicAvailabilityReason.faseInvalida =>
      'El producto debe estar en Aprovechamiento orgánico y oculto.',
    OrganicAvailabilityReason.agotado => 'Disponibilidad orgánica agotada.',
    OrganicAvailabilityReason.unknown =>
      rawReason == null ? null : 'Restricción: $rawReason',
    null => null,
  };

  factory OrganicAvailability.fromMap(Map<String, dynamic> map) {
    final rawUnit = map['unidad']?.toString().trim();
    final rawReason = map['motivo']?.toString().trim();
    final rawAvailable = map['disponible'];
    final rawRegistered = map['registrada'];
    final rawMovement = map['id_movimiento'];
    return OrganicAvailability(
      productId: map['id_producto']?.toString() ?? '',
      unit: ProductUnit.fromValue(rawUnit),
      rawUnit: rawUnit == null || rawUnit.isEmpty ? null : rawUnit,
      available: rawAvailable is num && rawAvailable.isFinite
          ? rawAvailable.toDouble()
          : null,
      registered: rawRegistered is num && rawRegistered.isFinite
          ? rawRegistered.toDouble()
          : 0.0,
      origin: OrganicAvailabilityOrigin.fromValue(map['origen']),
      movementId: rawMovement is num ? rawMovement.toInt() : null,
      reason: OrganicAvailabilityReason.fromValue(rawReason),
      rawReason: rawReason == null || rawReason.isEmpty ? null : rawReason,
      revision: (map['revision'] as num?)?.toInt() ?? 0,
      active: map['activa'] == true,
      visible: map['visible'] == true,
    );
  }
}
