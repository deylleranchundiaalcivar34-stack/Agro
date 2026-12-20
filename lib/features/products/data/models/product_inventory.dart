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
    this.reserved,
    this.movements,
    this.externalSales,
  });

  final String productId;
  final double quantity;
  final ProductUnit? unit;
  final bool incorporated;
  final double? organicQuantity;
  final double? reserved;
  final InventoryCapability? movements;
  final InventoryCapability? externalSales;

  // La cantidad destinada a orgánico queda fuera del saldo comercial.
  bool get depleted => incorporated && quantity == 0 && organicQuantity == null;

  /// El saldo reservado puede llegar de una consulta autorizada del libro.
  ProductInventory withReserved(double? amount) => ProductInventory(
    productId: productId,
    quantity: quantity,
    unit: unit,
    incorporated: incorporated,
    organicQuantity: organicQuantity,
    reserved: amount,
    movements: movements,
    externalSales: externalSales,
  );

  // Los movimientos cambian el disponible. Las reservas conservan su saldo.
  double balanceAfter(InventoryAction action, double amount) {
    final delta = (amount * 100).round();
    final signedDelta =
        action == InventoryAction.loss || action == InventoryAction.externalSale
        ? -delta
        : delta;
    return ((quantity * 100).round() + signedDelta) / 100;
  }

  String? balanceError(InventoryAction action, double amount) {
    final next = balanceAfter(action, amount);
    if (next < 0) return 'La cantidad supera el saldo libre disponible.';
    final committed = ((reserved ?? 0) * 100).round();
    if ((next * 100).round() + committed >
        (ProductQuantity.maximum * 100).round()) {
      return 'El saldo resultante supera la capacidad del inventario.';
    }
    return null;
  }

  factory ProductInventory.fromMap(Map<String, dynamic> map) {
    final productId = map['id_producto'];
    final quantity = map['cantidad_disponible'];
    final incorporated = map['incorporado'];
    final organicQuantity = map['cantidad_organica'];
    final unit = ProductUnit.fromValue(map['unidad_medida']);
    final operations = map['operaciones'];
    final reserved = map['reservado'];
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
      reserved:
          incorporated &&
              organicQuantity == null &&
              reserved is num &&
              reserved.isFinite &&
              reserved >= 0 &&
              reserved <= ProductQuantity.maximum
          ? reserved.toDouble()
          : null,
      movements: InventoryCapability.fromValue(
        operations is Map ? operations['inventario'] : null,
      ),
      externalSales: InventoryCapability.fromValue(
        operations is Map ? operations['ventas_externas'] : null,
      ),
    );
  }
}

/// Capacidad informada por HAB-02.2. El contrato anterior omite este dato.
class InventoryCapability {
  const InventoryCapability(this.enabled, {this.reason});

  final bool enabled;
  final String? reason;

  static InventoryCapability? fromValue(Object? value) {
    if (value is! Map || value['habilitada'] is! bool) return null;
    final reason = value['motivo'];
    return InventoryCapability(
      value['habilitada'] as bool,
      reason: reason is String ? reason : null,
    );
  }
}

/// Traduce motivos estables de HAB-02.2 sin mostrar mensajes internos de SQL.
String? inventoryReasonMessage(Object? reason, {bool externalSale = false}) =>
    switch (reason) {
      // Las dos capacidades pueden estar pausadas de forma independiente.
      'operacion_pausada' =>
        externalSale
            ? 'Las ventas fuera de Agro+ están temporalmente pausadas.'
            : 'Los movimientos de inventario están temporalmente pausados.',
      'no_autorizado' =>
        'Solo el productor titular puede realizar esta operación.',
      'fase_no_elegible' =>
        'La fase actual del producto no permite este movimiento.',
      'inventario_sin_apertura' =>
        'El inventario aún no tiene un saldo incorporado.',
      'inventario_no_conciliado' =>
        'El saldo requiere conciliación. Actualiza el inventario.',
      'unidad_incompatible' =>
        'La unidad cambió. Actualiza el inventario antes de continuar.',
      'saldo_insuficiente' =>
        'El saldo libre es insuficiente. Actualiza el inventario.',
      'capacidad_excedida' => 'La cantidad supera la capacidad del inventario.',
      _ => null,
    };

/// El ajuste admite signo; la entrada y la pérdida usan magnitudes positivas.
enum InventoryAction {
  entry('Agregar stock'),
  adjustment('Ajustar cantidad de inventario'),
  loss('Registrar pérdida'),
  externalSale('Registrar venta fuera de Agro+'),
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
