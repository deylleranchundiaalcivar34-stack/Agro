import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/agro_image_source.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/direct_purchase.dart';
import '../../data/models/product_quantity.dart';
import 'purchase_amount_format.dart';
import 'public_product_availability.dart';
import 'product_quantity_fields.dart';
import 'product_offer_preview.dart';

/// Presenta una estimación local del importe que calculará el servidor.
class CanonicalPurchaseDialog extends StatefulWidget {
  const CanonicalPurchaseDialog({
    super.key,
    required this.product,
    required this.price,
  });

  final AgriculturalProduct product;
  final String price;

  @override
  State<CanonicalPurchaseDialog> createState() =>
      _CanonicalPurchaseDialogState();
}

class _CanonicalPurchaseDialogState extends State<CanonicalPurchaseDialog> {
  String _quantity = '1';

  @override
  void initState() {
    super.initState();
    final announced = widget.product.availableQuantity;
    if (announced < 1 &&
        ProductQuantity.isValid(announced, unit: widget.product.unit)) {
      _quantity = ProductQuantity.format(announced);
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final unit = product.unit!;
    final photo = product.imagenUrl ?? product.fotografias.firstOrNull;
    final theme = Theme.of(context).textTheme;
    final quantity = _quantity.trim().replaceAll(',', '.');
    var error = ProductQuantity.validate(quantity, unit: unit);
    BigInt? cents;
    if (error == null) {
      if (ProductQuantity.parse(quantity) > product.availableQuantity) {
        error = 'La cantidad supera la cantidad anunciada.';
      } else {
        final estimate = estimatePurchaseCents(quantity, widget.price);
        if (estimate < BigInt.one || estimate > BigInt.from(9999999999)) {
          error = 'El total estimado está fuera del rango permitido.';
        } else {
          cents = estimate;
        }
      }
    }
    final total = cents == null
        ? '—'
        : '${cents ~/ BigInt.from(100)}.${(cents % BigInt.from(100)).toString().padLeft(2, '0')} USD';
    const placeholder = SizedBox.square(
      dimension: 60,
      child: Icon(Icons.image_outlined, color: AppColors.textSecondary),
    );
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      title: const Text('Solicitar compra'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: photo == null || photo.isEmpty
                      ? placeholder
                      : CachedNetworkImage(
                          imageUrl: AgroImageSource.thumbnail(
                            photo,
                            AgroImageSource.pixels(
                              60,
                              MediaQuery.devicePixelRatioOf(context),
                            ),
                          ),
                          width: 60,
                          height: 60,
                          fit: BoxFit.cover,
                          memCacheWidth: AgroImageSource.pixels(
                            60,
                            MediaQuery.devicePixelRatioOf(context),
                          ),
                          errorWidget: (_, _, _) => placeholder,
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(product.name, style: theme.titleSmall),
                      Text(
                        'Cantidad anunciada: ${product.quantityWithUnit}',
                        style: theme.bodyMedium,
                      ),
                      Text(
                        '${ProductOfferPreview.priceLabel(unit)}: ${formatPurchaseAmount(widget.price)}',
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              publicProductAvailabilityNotice,
              style: theme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: _quantity,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [ProductQuantityInputFormatter()],
              decoration: InputDecoration(
                labelText: 'Cantidad solicitada (${unit.symbol})',
                errorText: error,
                errorMaxLines: 3,
              ),
              onChanged: (value) => setState(() => _quantity = value),
            ),
            const SizedBox(height: 16),
            Text('Total estimado', style: theme.labelLarge),
            Text(
              total,
              style: theme.titleLarge?.copyWith(color: AppColors.primary),
            ),
            const SizedBox(height: 4),
            Text(
              'Precio por medida × cantidad solicitada. No confirma la compra.',
              style: theme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Volver'),
        ),
        FilledButton(
          onPressed: error == null
              ? () => Navigator.of(context).pop(quantity)
              : null,
          child: const Text('Enviar solicitud'),
        ),
      ],
    );
  }
}
