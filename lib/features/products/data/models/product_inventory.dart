import 'product_quantity.dart';
import 'product_unit.dart';

/// Control de interfaz; la autorización comercial se comprueba en Supabase.
const inventoryEnabled = bool.fromEnvironment('AGRO_INVENTORY_ENABLED');
const externalSalesEnabled = bool.fromEnvironment(
  'AGRO_EXTERNAL_SALES_ENABLED',
);

/// Saldo consultado y estado de incorporación devueltos por el servidor.
class ProductInventory {
  const ProductInventory({
    required this.productId,
    required this.quantity,
    required this.unit,
    required this.incorporated,
    this.organicQuantity,
  });

  final String productId;
  final double quantity;
  final ProductUnit? unit;
  final bool incorporated;
  final double? organicQuantity;

  // La cantidad destinada a orgánico queda fuera del saldo comercial.
  bool get depleted => incorporated && quantity == 0 && organicQuantity == null;

  factory ProductInventory.fromMap(Map<String, dynamic> map) {
    final productId = map['id_producto'];
    final quantity = map['cantidad_disponible'];
    final incorporated = map['incorporado'];
    final organicQuantity = map['cantidad_organica'];
    final unit = ProductUnit.fromValue(map['unidad_medida']);
    if (productId is! String ||
        quantity is! num ||
        !quantity.isFinite ||
        quantity < 0 ||
        quantity > ProductQuantity.maximum ||
        incorporated is! bool ||
        (organicQuantity != null &&
            (organicQuantity is! num ||
                !organicQuantity.isFinite ||
                organicQuantity <= 0 ||
                organicQuantity > ProductQuantity.maximum ||
                quantity != 0 ||
                !incorporated)) ||
        (incorporated && unit == null)) {
      throw const FormatException('Respuesta de inventario inválida.');
    }
    return ProductInventory(
      productId: productId,
      quantity: quantity.toDouble(),
      unit: unit,
      incorporated: incorporated,
      organicQuantity: (organicQuantity as num?)?.toDouble(),
    );
  }
}

/// El ajuste admite signo; la entrada y la pérdida usan magnitudes positivas.
enum InventoryAction {
  entry('Añadir cantidad'),
  adjustment('Ajustar cantidad'),
  loss('Registrar pérdida'),
  externalSale('Registrar venta externa'),
  externalCorrection('Corregir venta');

  const InventoryAction(this.label);
  final String label;

  static const manual = [entry, adjustment, loss];
  bool get isExternal => !manual.contains(this);

  // El ajuste firmado comparte magnitud con el libro, pero conserva su tipo.
  String ledgerType(double quantity) => switch (this) {
    entry => 'entrada',
    adjustment => quantity < 0 ? 'ajuste_negativo' : 'ajuste_positivo',
    loss => 'perdida',
    externalSale => 'venta_externa',
    externalCorrection => 'correccion_venta_externa',
  };

  String? validateQuantity(String? input, ProductUnit unit) {
    final text = (input ?? '').trim();
    final magnitude = this == adjustment && text.startsWith('-')
        ? text.substring(1)
        : text;
    if (magnitude != magnitude.trim()) return 'Revisa el signo de la cantidad.';
    return ProductQuantity.validate(magnitude, unit: unit);
  }
}

/// La presencia en el diario indica que todavía falta resolver la operación.
class PendingInventoryOperation {
  const PendingInventoryOperation(this.movement, this.createdAt);
  final InventoryMovement movement;
  final DateTime createdAt;
}

enum InventoryReceipt { absent, confirmed, conflict }

/// Solicitud inmutable que se conserva íntegra cuando la respuesta es incierta.
class InventoryMovement {
  const InventoryMovement({
    required this.action,
    required this.quantity,
    required this.reason,
    required this.key,
    this.external,
  });

  final InventoryAction action;
  final double quantity;
  final String reason;
  final String key;
  final ExternalInventoryFields? external;

  static String? validateReason(String? input) {
    final length = (input ?? '').trim().runes.length;
    return length < 1 || length > 500
        ? 'Ingresa un motivo de 1 a 500 caracteres.'
        : null;
  }
}

/// Datos inmutables del intento. El precio se guarda como decimal de hasta cuatro cifras.
class ExternalInventoryFields {
  const ExternalInventoryFields({
    required this.unit,
    this.channel,
    this.effectiveDate,
    this.unitPrice,
    this.originalId,
    this.recovered = false,
  });

  final ProductUnit unit;
  final String? channel;
  final String? effectiveDate;
  final String? unitPrice;
  final String? originalId;
  final bool recovered;

  static const channels = {
    'mercado': 'Mercado',
    'feria': 'Feria',
    'terreno': 'Terreno',
    'intermediario': 'Intermediario',
    'otro': 'Otro',
  };

  static String dateText(DateTime date) =>
      date.toIso8601String().split('T').first;
  static String get businessDate =>
      dateText(DateTime.now().toUtc().subtract(const Duration(hours: 5)));

  static String? validatePrice(String? input) {
    final value = (input ?? '').trim().replaceAll(',', '.');
    if (value.isEmpty) return null;
    if (!RegExp(r'^\d{1,8}(\.\d{1,4})?$').hasMatch(value) ||
        double.parse(value) > ProductQuantity.maximum) {
      return 'Usa un precio entre 0 y 99.999.999,99 con hasta cuatro decimales.';
    }
    return null;
  }

  // Multiplica centésimas de cantidad por diezmilésimas de USD y redondea a centavos.
  static int estimateCents(double quantity, String price) {
    final parts = price.split('.');
    final fraction = parts.length == 2 ? parts.last.padRight(4, '0') : '0000';
    final scaled = BigInt.parse('${parts.first}$fraction');
    final cents =
        (BigInt.from((quantity * 100).round()) * scaled + BigInt.from(5000)) ~/
        BigInt.from(10000);
    return cents > BigInt.from(9999999999) ? 10000000000 : cents.toInt();
  }

  bool validFor(InventoryAction action, double quantity, String reason) {
    if (!ProductQuantity.isValid(quantity, unit: unit) ||
        reason != reason.trim()) {
      return false;
    }
    if (action == InventoryAction.externalCorrection) {
      return recovered &&
          originalId != null &&
          RegExp(r'^[1-9]\d*$').hasMatch(originalId!) &&
          BigInt.parse(originalId!) <= BigInt.parse('9223372036854775807') &&
          channel == null &&
          effectiveDate == null &&
          unitPrice == null &&
          InventoryMovement.validateReason(reason) == null;
    }
    final date = effectiveDate;
    final parsed = date == null ? null : DateTime.tryParse('${date}T00:00:00Z');
    return action == InventoryAction.externalSale &&
        !recovered &&
        originalId == null &&
        channels.containsKey(channel) &&
        reason.runes.length <= 500 &&
        (date == null ||
            (parsed != null &&
                dateText(parsed) == date &&
                date.compareTo(businessDate) <= 0)) &&
        (unitPrice == null ||
            (unitPrice!.isNotEmpty &&
                unitPrice == unitPrice!.trim() &&
                !unitPrice!.contains(',') &&
                validatePrice(unitPrice) == null &&
                estimateCents(quantity, unitPrice!) <= 9999999999));
  }

  Map<String, dynamic> toMap() => {
    'unidad': unit.value,
    'canal': channel,
    'fecha_efectiva': effectiveDate,
    'precio_unitario': unitPrice,
    'id_original': originalId,
    'recuperado': recovered,
  };

  factory ExternalInventoryFields.fromMap(Map<String, dynamic> map) =>
      ExternalInventoryFields(
        unit:
            ProductUnit.fromValue(map['unidad']) ??
            (throw const FormatException('Unidad de operación inválida.')),
        channel: map['canal'] as String?,
        effectiveDate: map['fecha_efectiva'] as String?,
        unitPrice: map['precio_unitario'] as String?,
        originalId: map['id_original'] as String?,
        recovered: map['recuperado'] as bool,
      );
}
