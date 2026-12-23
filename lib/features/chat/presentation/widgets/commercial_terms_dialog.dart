import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../products/data/models/direct_purchase.dart';
import '../../../products/data/models/product_quantity.dart';
import '../../../products/data/models/product_unit.dart';
import '../../../products/presentation/widgets/product_quantity_fields.dart';
import '../../../products/presentation/widgets/purchase_amount_format.dart';

Future<Map<String, String>?> showCommercialTermsSheet(
  BuildContext context, {
  required String name,
  required ProductUnit unit,
  required String quantity,
  required String price,
  required bool counter,
  String? publishedPrice,
  bool allowMessage = false,
}) => showModalBottomSheet<Map<String, String>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: CommercialTermsDialog(
      name: name,
      unit: unit,
      quantity: quantity,
      price: price,
      counter: counter,
      publishedPrice: publishedPrice,
      allowMessage: allowMessage,
    ),
  ),
);

class CommercialTermsDialog extends StatefulWidget {
  const CommercialTermsDialog({
    super.key,
    required this.name,
    required this.unit,
    required this.quantity,
    required this.price,
    required this.counter,
    this.publishedPrice,
    this.allowMessage = false,
  });
  final String name, quantity, price;
  final ProductUnit unit;
  final bool counter;
  final String? publishedPrice;
  final bool allowMessage;
  @override
  State<CommercialTermsDialog> createState() => _CommercialTermsDialogState();
}

class _CommercialTermsDialogState extends State<CommercialTermsDialog> {
  late String _quantity = widget.quantity, _price = widget.price;
  String _message = '';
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
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight:
            (MediaQuery.sizeOf(context).height -
                    MediaQuery.viewInsetsOf(context).bottom -
                    MediaQuery.paddingOf(context).top -
                    64)
                .clamp(120.0, 720.0),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    widget.counter ? 'Contraofertar' : 'Nueva propuesta',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.name,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (widget.counter)
                    Text(
                      'Propuesta recibida: ${widget.quantity} ${widget.unit.symbol} · ${formatPurchaseAmount(widget.price)} USD/${widget.unit.symbol}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  Text(
                    widget.publishedPrice == null
                        ? 'Precio publicado no disponible en este acuerdo.'
                        : 'Precio publicado: ${formatPurchaseAmount(widget.publishedPrice!)} USD/${widget.unit.symbol}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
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
                  if (widget.allowMessage) ...[
                    TextFormField(
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Mensaje opcional',
                      ),
                      onChanged: (value) => _message = value,
                    ),
                    const SizedBox(height: 8),
                  ],
                  const Text(
                    'Enviar una propuesta no confirma disponibilidad ni reserva.',
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: SafeArea(
              top: false,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Volver'),
                  ),
                  FilledButton(
                    onPressed: totalValid
                        ? () => Navigator.pop(context, {
                            'p_cantidad': quantity,
                            'p_precio': price,
                            if (widget.allowMessage &&
                                _message.trim().isNotEmpty)
                              'p_observacion': _message.trim(),
                          })
                        : null,
                    child: const Text('Enviar propuesta'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
