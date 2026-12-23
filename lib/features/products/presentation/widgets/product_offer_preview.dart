import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/direct_purchase.dart';
import '../../data/models/product_inventory.dart';
import '../../data/models/product_quantity.dart';
import '../../data/models/product_unit.dart';
import 'purchase_amount_format.dart';

/// Misma precisión y cálculo decimal de las solicitudes, sin reservar stock.
class ProductOfferPreview extends StatelessWidget {
  const ProductOfferPreview({
    super.key,
    required this.quantity,
    required this.price,
    required this.unit,
    required this.presale,
  });

  final TextEditingController quantity;
  final TextEditingController price;
  final ProductUnit? unit;
  final bool presale;

  static String? validatePrice(String? input) {
    final value = (input ?? '').trim().replaceAll(',', '.');
    if (value.isEmpty) return 'Ingresa el precio por unidad de medida.';
    final error = ExternalInventoryFields.validatePrice(value);
    if (error != null) return error;
    if (double.parse(value) <= 0) return 'El precio debe ser mayor que 0.';
    return null;
  }

  static String priceLabel(ProductUnit? unit) => switch (unit) {
    ProductUnit.kg => 'Precio por kg (USD)',
    ProductUnit.lb => 'Precio por libra (USD)',
    ProductUnit.unidad => 'Precio por unidad (USD)',
    null => 'Precio unitario (USD)',
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([quantity, price]),
    builder: (context, _) {
      final amount = quantity.text.trim().replaceAll(',', '.');
      final cost = price.text.trim().replaceAll(',', '.');
      if (unit == null ||
          ProductQuantity.validate(amount, unit: unit) != null ||
          validatePrice(cost) != null) {
        return const SizedBox.shrink();
      }
      final cents = estimatePurchaseCents(amount, cost);
      final total =
          '${cents ~/ BigInt.from(100)},${(cents % BigInt.from(100)).toString().padLeft(2, '0')}';
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: AgroPanel(
          color: AppColors.primarySurface,
          padding: const EdgeInsets.all(12),
          child: Text(
            '${ProductQuantity.format(double.parse(amount))} ${unit!.symbol} ${presale ? 'estimados' : 'disponibles'} · '
            '\$${formatPurchaseAmount(cost).replaceAll('.', ',')}/${unit!.symbol}\n'
            'Valor estimado del lote: \$$total',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      );
    },
  );
}
