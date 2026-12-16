import 'package:flutter/material.dart';

import '../../data/models/product_inventory.dart';
import '../../data/models/product_quantity.dart';

/// Presenta el saldo antes y después con la unidad del libro.
class StockBalancePreview extends StatelessWidget {
  const StockBalancePreview({
    super.key,
    required this.stock,
    required this.action,
    required this.quantity,
  });

  final ProductInventory stock;
  final InventoryAction action;
  final double quantity;

  @override
  Widget build(BuildContext context) {
    final unit = stock.unit;
    if (unit == null) return const SizedBox.shrink();
    if (stock.balanceError(action, quantity) case final error?) {
      return Text(
        error,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
    }
    String amount(double value) =>
        '${ProductQuantity.format(value)} ${unit.symbol}';
    return Text(
      'Saldo disponible: ${amount(stock.quantity)} → '
      '${amount(stock.balanceAfter(action, quantity))}',
      style: Theme.of(context).textTheme.titleSmall,
    );
  }
}
