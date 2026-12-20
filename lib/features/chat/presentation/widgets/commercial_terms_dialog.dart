import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../products/data/models/direct_purchase.dart';
import '../../../products/data/models/product_quantity.dart';
import '../../../products/data/models/product_unit.dart';
import '../../../products/presentation/widgets/product_quantity_fields.dart';
import '../../../products/presentation/widgets/purchase_amount_format.dart';

class CommercialTermsDialog extends StatefulWidget {
  const CommercialTermsDialog({
    super.key,
    required this.name,
    required this.unit,
    required this.quantity,
    required this.price,
    required this.counter,
  });
  final String name, quantity, price;
  final ProductUnit unit;
  final bool counter;
  @override
  State<CommercialTermsDialog> createState() => _CommercialTermsDialogState();
}

class _CommercialTermsDialogState extends State<CommercialTermsDialog> {
  late String _quantity = widget.quantity, _price = widget.price;
  String normalize(String value) => value.trim().replaceAll(',', '.');
  @override
  Widget build(BuildContext context) {
    final quantity = normalize(_quantity), price = normalize(_price);
    final quantityError = ProductQuantity.validate(quantity, unit: widget.unit);
    final priceError = isCommercialPrice(price)
        ? null
        : 'Precio positivo, máximo 4 decimales.';
    final cents = quantityError == null && priceError == null
        ? estimatePurchaseCents(quantity, price)
        : null;
    final totalValid =
        cents != null &&
        cents >= BigInt.one &&
        cents <= BigInt.from(9999999999);
    return AlertDialog(
      scrollable: true,
      title: Text(widget.counter ? 'Contraoferta' : 'Nueva propuesta'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.name, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: _quantity,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [ProductQuantityInputFormatter()],
              decoration: InputDecoration(
                labelText: 'Cantidad (${widget.unit.symbol})',
                errorText: quantityError,
                errorMaxLines: 3,
              ),
              onChanged: (value) => setState(() => _quantity = value),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [ProductQuantityInputFormatter()],
              decoration: InputDecoration(
                labelText: 'Precio por ${widget.unit.symbol} (USD)',
                errorText: priceError,
                errorMaxLines: 3,
              ),
              onChanged: (value) => setState(() => _price = value),
            ),
            const SizedBox(height: 12),
            Text(
              totalValid
                  ? 'Total propuesto: ${formatPurchaseAmount('${cents ~/ BigInt.from(100)}.${(cents % BigInt.from(100)).toString().padLeft(2, '0')}')} USD'
                  : 'Total fuera de rango o pendiente de datos válidos.',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(color: AppColors.primary),
            ),
            const SizedBox(height: 8),
            const Text(
              'Enviar una propuesta no confirma disponibilidad ni reserva.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Volver'),
        ),
        FilledButton(
          onPressed: totalValid
              ? () => Navigator.pop(context, {
                  'p_cantidad': quantity,
                  'p_precio': price,
                })
              : null,
          child: const Text('Enviar propuesta'),
        ),
      ],
    );
  }
}
