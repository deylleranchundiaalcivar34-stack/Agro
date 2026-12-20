import 'product_quantity.dart';
import 'product_unit.dart';

/// Datos de inventario y pedidos para la tarjeta privada. Nulo indica un dato
/// que la lectura no pudo verificar; cero es un valor confirmado.
class PublicationSummary {
  const PublicationSummary({
    this.available,
    this.reserved,
    this.activeOrders,
    this.unit,
    this.organicQuantity,
    this.organicOfferActive,
    this.canMoveStock,
    this.canSellExternally,
  });

  final double? available;
  final double? reserved;
  final int? activeOrders;
  final ProductUnit? unit;
  final double? organicQuantity;
  final bool? organicOfferActive;
  final bool? canMoveStock;
  final bool? canSellExternally;

  factory PublicationSummary.fromMap(Map<String, dynamic> row) {
    final operations = row['operaciones'];
    bool? enabled(String name) {
      final operation = operations is Map ? operations[name] : null;
      final value = operation is Map ? operation['habilitada'] : null;
      return value is bool ? value : null;
    }

    final orders = row['pedidos_activos'];
    final organicOffer = row['oferta_organica_activa'];
    return PublicationSummary(
      available: quantity(row['disponible']),
      reserved: quantity(row['reservado']),
      activeOrders: orders is int && orders >= 0 ? orders : null,
      unit: ProductUnit.fromValue(row['unidad_medida']),
      organicQuantity: quantity(row['cantidad_organica']),
      organicOfferActive: organicOffer is bool ? organicOffer : null,
      canMoveStock: enabled('inventario'),
      canSellExternally: enabled('ventas_externas'),
    );
  }

  static double? quantity(Object? value) =>
      value is num &&
          value.isFinite &&
          value >= 0 &&
          value <= ProductQuantity.maximum
      ? value.toDouble()
      : null;
}
