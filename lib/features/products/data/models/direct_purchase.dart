import 'agricultural_product.dart';
import '../../../chat/data/models/unified_chat.dart';
import 'product_quantity.dart';
import 'product_unit.dart';

/// La activación comercial es independiente del inventario.
const commercialNegotiationEnabled =
    !unifiedChatEnabled &&
    bool.fromEnvironment('AGRO_COMMERCIAL_NEGOTIATION_ENABLED');

bool canRequestDirectPurchase(AgriculturalProduct product, String account) =>
    canNegotiateProduct(product, account) &&
    product.unitPrice.isFinite &&
    product.unitPrice > 0 &&
    product.unitPrice <= ProductQuantity.maximum &&
    double.parse(product.unitPrice.toStringAsFixed(4)) == product.unitPrice;

bool canNegotiateProduct(AgriculturalProduct product, String account) =>
    product.producerId != account &&
    product.isPublished &&
    (product.isPresale || product.isDirectSale) &&
    product.unit != null &&
    product.availableQuantity.isFinite &&
    product.availableQuantity > 0;

/// Los textos decimales preservan la intención original y los importes confirmados.
class DirectPurchaseAttempt {
  const DirectPurchaseAttempt({
    required this.account,
    required this.productId,
    required this.productName,
    required this.chatId,
    required this.key,
    required this.quantity,
    required this.unit,
    this.reviewedPhase,
    required this.expectedPrice,
    required this.observation,
    this.operation = 'crear_directa',
    this.negotiationId,
    this.proposalId,
    this.version,
    this.usesV2 = true,
  });

  final String account;
  final String productId;
  final String productName;
  final String chatId;
  final String key;
  final String quantity;
  final ProductUnit unit;
  final String? reviewedPhase;
  final String expectedPrice;
  final String observation;
  final String operation;
  final String? negotiationId;
  final String? proposalId;
  final int? version;
  final bool usesV2;

  // La solicitud versionada conserva las expectativas que el servidor revisará bajo bloqueo.
  Map<String, dynamic> get commercialArguments => {
    'p_accion': operation,
    'p_producto': productId,
    'p_chat': chatId,
    'p_clave': key,
    if (operation != 'rechazar' && operation != 'cancelar') ...{
      'p_unidad_esperada': unit.value,
      'p_fase_esperada': reviewedPhase,
    },
    'p_negociacion': ?negotiationId,
    'p_propuesta': ?proposalId,
    'p_version': ?version,
    if (operation == 'crear_directa' ||
        operation == 'crear' ||
        operation == 'contraofertar') ...{
      'p_cantidad': quantity,
      'p_precio': expectedPrice,
      if (observation.isNotEmpty) 'p_observacion': observation,
    },
  };

  Map<String, dynamic> get arguments => {
    'p_producto': productId,
    'p_chat': chatId,
    'p_cantidad': quantity,
    'p_precio_esperado': expectedPrice,
    'p_clave': key,
    if (observation.isNotEmpty) 'p_observacion': observation,
  };

  Map<String, dynamic> toMap() => {
    ...arguments,
    'cuenta': account,
    'tipo': 'compra_directa',
    'unidad': unit.value,
    'fase_revisada': reviewedPhase,
    'nombre': productName,
    'accion': operation,
    'contrato': usesV2 ? 'v2' : 'legado',
    'negociacion': ?negotiationId,
    'propuesta': ?proposalId,
    'version': ?version,
  };

  factory DirectPurchaseAttempt.fromMap(Map<String, dynamic> row) {
    final unit = ProductUnit.fromValue(row['unidad']);
    final quantity = row['p_cantidad'];
    final price = row['p_precio_esperado'];
    final observation = row['p_observacion'] as String? ?? '';
    final operation = row['accion'] as String? ?? 'crear_directa';
    final response = operation != 'crear_directa' && operation != 'crear';
    if (row['tipo'] != 'compra_directa' ||
        ![
          'crear_directa',
          'crear',
          'aceptar',
          'rechazar',
          'contraofertar',
          'cancelar',
        ].contains(operation) ||
        (response &&
            (row['negociacion'] is! String ||
                row['propuesta'] is! String ||
                row['version'] is! int ||
                (row['version'] as int) < 1)) ||
        unit == null ||
        quantity is! String ||
        ProductQuantity.validate(quantity, unit: unit) != null ||
        price is! String ||
        !RegExp(r'^\d{1,8}(\.\d{1,4})?$').hasMatch(price) ||
        double.parse(price) <= 0 ||
        double.parse(price) > ProductQuantity.maximum ||
        observation.runes.length > 500 ||
        observation.trim() != observation) {
      throw const FormatException('Solicitud comercial pendiente inválida.');
    }
    for (final field in ['cuenta', 'p_producto', 'p_chat', 'p_clave']) {
      if (row[field] is! String ||
          !RegExp(r'^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$')
              .hasMatch(row[field] as String)) {
        throw const FormatException('Identificador comercial inválido.');
      }
    }
    return DirectPurchaseAttempt(
      account: row['cuenta'] as String,
      productId: row['p_producto'] as String,
      productName: row['nombre'] as String,
      chatId: row['p_chat'] as String,
      key: row['p_clave'] as String,
      quantity: quantity,
      unit: unit,
      reviewedPhase: row['fase_revisada'] as String?,
      expectedPrice: price,
      observation: observation,
      operation: operation,
      negotiationId: row['negociacion'] as String?,
      proposalId: row['propuesta'] as String?,
      version: row['version'] as int?,
      usesV2:
          row['contrato'] == 'v2' ||
          (row['contrato'] == null && row.containsKey('accion')),
    );
  }
}

/// Estados del recibo autorizado, independiente de cualquier RPC de escritura.
enum CommercialReceiptStatus { absent, confirmed, conflict }

class CommercialReceiptCheck {
  const CommercialReceiptCheck(this.status, [this.receipt]);
  final CommercialReceiptStatus status;
  final CommercialReceipt? receipt;
}

/// El recibo identifica la versión exacta que se creó, aunque después haya cambiado.
class CommercialReceipt {
  CommercialReceipt.fromMap(Map<String, dynamic> row)
    : negotiationId = _nonEmpty(row['id_negociacion']),
      proposalId = _nonEmpty(row['id_propuesta']),
      version = row['version'] as int,
      status = _nonEmpty(row['estado']);

  final String negotiationId;
  final String proposalId;
  final int version;
  final String status;
}

/// Proyección reutilizable para las tarjetas comerciales de la conversación.
class CommercialProposal {
  CommercialProposal.fromMap(Map<String, dynamic> row)
    : id = _nonEmpty(row['id_propuesta']),
      version = row['version'] as int,
      unit =
          ProductUnit.fromValue(row['unidad']) ??
          (throw const FormatException('Unidad comercial inválida.')),
      quantity = _nonEmpty(row['cantidad']),
      price = _nonEmpty(row['precio_unitario']),
      total = _nonEmpty(row['total']),
      currency = _nonEmpty(row['moneda']),
      phase = row['fase'] as String?,
      authorId = row['id_autor'] as String?,
      previousId = row['id_anterior'] as String?,
      observation = row['observacion'] as String?,
      createdAt = DateTime.tryParse(row['creado_en'] as String? ?? ''),
      status = _nonEmpty(row['estado']);

  final String id;
  final int version;
  final ProductUnit unit;
  final String quantity;
  final String price;
  final String total;
  final String currency;
  final String? phase;
  final String? authorId;
  final String? previousId;
  final String? observation;
  final DateTime? createdAt;
  final String status;
}

class CommercialNegotiation {
  CommercialNegotiation.fromMap(Map<String, dynamic> row)
    : id = _nonEmpty(row['id_negociacion']),
      productId = _nonEmpty(row['id_producto']),
      chatId = _nonEmpty(row['id_conversacion'] ?? row['id_chat']),
      origin = _nonEmpty(row['origen']),
      status = _nonEmpty(row['estado']),
      currentProposalId = row['id_propuesta_actual'] as String?,
      canAccept = row['puede_evaluar_aceptacion'] == true,
      proposals = List.unmodifiable(
        (row['propuestas'] as List).map(
          (value) => CommercialProposal.fromMap(value as Map<String, dynamic>),
        ),
      );

  final String id;
  final String productId;
  final String chatId;
  final String origin;
  final String status;
  final String? currentProposalId;
  final bool canAccept;
  final List<CommercialProposal> proposals;

  CommercialProposal? get currentProposal {
    if (proposals.isEmpty) return null;
    if (currentProposalId != null) {
      for (final proposal in proposals) {
        if (proposal.id == currentProposalId) return proposal;
      }
    }
    return proposals.last;
  }
}

String _nonEmpty(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  throw const FormatException('Respuesta comercial inválida.');
}

bool isCommercialPrice(String? value) =>
    value != null &&
    RegExp(r'^\d{1,8}(\.\d{1,4})?$').hasMatch(value) &&
    double.parse(value) > 0 &&
    double.parse(value) <= ProductQuantity.maximum;

/// Calcula el importe informativo en centavos, sin multiplicación flotante.
BigInt estimatePurchaseCents(String quantity, String price) {
  BigInt scaled(String raw, int decimals) {
    final parts = raw.replaceAll(',', '.').split('.');
    final fraction = parts.length == 2
        ? parts.last.padRight(decimals, '0')
        : ''.padRight(decimals, '0');
    return BigInt.parse('${parts.first}$fraction');
  }

  return (scaled(quantity, 2) * scaled(price, 4) + BigInt.from(5000)) ~/
      BigInt.from(10000);
}
