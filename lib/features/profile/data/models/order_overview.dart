/// Conserva los campos históricos ausentes como nulos.
class OrderOverview {
  OrderOverview.fromMap(Map<String, dynamic> row)
    : id = row['id'] as String,
      buyer = row['comprador'] as String?,
      producer = row['productor'] as String?,
      agreement = row['negociacion'] as String?,
      conversation = row['conversacion'] as String?,
      origin = row['origen'] as String?,
      date = DateTime.tryParse(row['fecha'] as String? ?? ''),
      currency = row['moneda'] as String?,
      total = row['total'] as num,
      state = row['estado'] as String?,
      lines = (row['lineas'] as List)
          .map(
            (line) => OrderOverviewLine.fromMap(line as Map<String, dynamic>),
          )
          .toList(growable: false);

  final String id;
  final String? buyer,
      producer,
      agreement,
      conversation,
      origin,
      currency,
      state;
  final DateTime? date;
  final num total;
  final List<OrderOverviewLine> lines;
}

class OrderOverviewLine {
  OrderOverviewLine.fromMap(Map<String, dynamic> row)
    : product = row['producto'] as String?,
      name = row['nombre'] as String?,
      quantity = row['cantidad'] as num?,
      unit = row['unidad'] as String?,
      price = row['precio'] as num?;

  final String? product, name, unit;
  final num? quantity, price;
}

class OrdersOverviewPage {
  const OrdersOverviewPage(this.orders, this.counts, this.photos, this.hasMore);

  final List<OrderOverview> orders;
  final Map<String, int> counts;
  final Map<String, String> photos;
  final bool hasMore;
}
