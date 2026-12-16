import 'product_unit.dart';

/// Tipos del libro y su efecto sobre el saldo comercial.
enum InventoryMovementType {
  opening('apertura', 'Apertura', '+'),
  entry('entrada', 'Entrada', '+'),
  increase('ajuste_positivo', 'Ajuste positivo', '+'),
  decrease('ajuste_negativo', 'Ajuste negativo', '−'),
  loss('perdida', 'Pérdida', '−'),
  harvest('regularizacion_cosecha', 'Regularización de cosecha', '+'),
  organic('destino_organico', 'Aprovechamiento orgánico', '−'),
  externalSale('venta_externa', 'Venta externa', '−'),
  externalCorrection(
    'correccion_venta_externa',
    'Corrección de venta externa',
    '+',
  ),
  // La entrega y la pérdida reservada disminuyen únicamente el comprometido.
  reservation('reserva', 'Reserva de pedido', '−'),
  reservationRelease('liberacion_reserva', 'Liberación de reserva', '+'),
  reservationDelivery('entrega_reserva', 'Entrega de reserva', ''),
  reservationLoss('perdida_reservada', 'Pérdida reservada', ''),
  unknown('', 'Movimiento de tipo nuevo', '');

  const InventoryMovementType(this.code, this.label, this.sign);
  final String code;
  final String label;
  final String sign;
}

/// Agrupa ambos ajustes sin cambiar su significado en el listado.
enum InventoryHistoryFilter {
  all('Todos los movimientos', []),
  opening('Apertura', [InventoryMovementType.opening]),
  entries('Entradas', [InventoryMovementType.entry]),
  adjustments('Ajustes', [
    InventoryMovementType.increase,
    InventoryMovementType.decrease,
  ]),
  losses('Pérdidas', [InventoryMovementType.loss]),
  harvest('Regularización de cosecha', [InventoryMovementType.harvest]),
  organic('Aprovechamiento orgánico', [InventoryMovementType.organic]),
  externalSales('Ventas externas', [InventoryMovementType.externalSale]),
  externalCorrections('Correcciones de ventas externas', [
    InventoryMovementType.externalCorrection,
  ]);

  const InventoryHistoryFilter(this.label, this.types);
  final String label;
  final List<InventoryMovementType> types;
}

/// Representación de solo lectura. El identificador conserva toda su precisión.
class InventoryHistoryItem {
  InventoryHistoryItem.fromMap(Map<String, dynamic> map)
    : id = _id(map['id_movimiento']),
      type = InventoryMovementType.values.firstWhere(
        (type) => type.code == map['tipo'],
        orElse: () => InventoryMovementType.unknown,
      ),
      typeCode = _typeCode(map['tipo']),
      unit =
          ProductUnit.fromValue(map['unidad_medida']) ??
          (throw const FormatException('Unidad de movimiento inválida.')),
      quantity = _amount(map['cantidad']),
      previousBalance = _amount(map['saldo_anterior']),
      balance = _amount(map['saldo_posterior']),
      date = DateTime.parse(map['registrado_en'] as String),
      reason = map['motivo'] as String,
      external = switch (map['tipo']) {
        'venta_externa' ||
        'correccion_venta_externa' => InventoryExternalDetails.fromMap(map),
        _ => null,
      };

  final String id;
  final InventoryMovementType type;
  final String typeCode;
  final ProductUnit unit;
  final double quantity;
  final double previousBalance;
  final double balance;
  final DateTime date;
  final String reason;
  final InventoryExternalDetails? external;

  static String _typeCode(Object? value) {
    if (value is String && value.trim().isNotEmpty) return value;
    throw const FormatException('Tipo de movimiento inválido.');
  }

  static String _id(Object? value) {
    if (value is String && RegExp(r'^[1-9][0-9]*$').hasMatch(value)) {
      return value;
    }
    throw const FormatException('Identificador de movimiento inválido.');
  }

  static double _amount(Object? value) {
    if (value is num && value.isFinite && value >= 0) return value.toDouble();
    throw const FormatException('Cantidad de movimiento inválida.');
  }
}

/// Metadatos privados del asiento V2. El dinero se conserva como texto decimal.
class InventoryExternalDetails {
  InventoryExternalDetails.fromMap(Map<String, dynamic> map)
    : channel = map['canal'] as String?,
      unitPrice = _decimal(map['precio_unitario'], 4),
      amount = _decimal(map['importe'], 2),
      amountSource = map['origen_importe'] as String?,
      effectiveDate = _dateOnly(map['fecha_efectiva']),
      observation = map['observacion'] as String?,
      originalId = map['id_original'] == null
          ? null
          : InventoryHistoryItem._id(map['id_original']);

  final String? channel;
  final String? unitPrice;
  final String? amount;
  final String? amountSource;
  final DateTime? effectiveDate;
  final String? observation;
  final String? originalId;

  static String? _decimal(Object? value, int scale) {
    if (value == null) return null;
    if (value is String &&
        RegExp('^[0-9]+(?:\\.[0-9]{1,$scale})?\$').hasMatch(value)) {
      return value;
    }
    throw const FormatException('Importe de historial inválido.');
  }

  // La fecha efectiva es un día de calendario, independiente de la zona horaria.
  static DateTime? _dateOnly(Object? value) {
    if (value == null) return null;
    if (value is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      final parsed = DateTime.tryParse('${value}T00:00:00Z');
      if (parsed != null && parsed.toIso8601String().startsWith(value)) {
        return parsed;
      }
    }
    throw const FormatException('Fecha efectiva de historial inválida.');
  }
}

/// El cursor es exclusivo y solo existe cuando el servidor encontró otra página.
class InventoryHistoryPage {
  const InventoryHistoryPage(this.items, this.cursor);

  factory InventoryHistoryPage.fromMap(Map<String, dynamic> map) {
    final rows = map['movimientos'] as List<dynamic>;
    final items = List<InventoryHistoryItem>.unmodifiable(
      rows.map(
        (row) => InventoryHistoryItem.fromMap(row as Map<String, dynamic>),
      ),
    );
    final cursor = map['cursor'];
    if (cursor != null && (items.isEmpty || cursor != items.last.id)) {
      throw const FormatException('Cursor de historial inválido.');
    }
    return InventoryHistoryPage(items, cursor as String?);
  }

  final List<InventoryHistoryItem> items;
  final String? cursor;
}
