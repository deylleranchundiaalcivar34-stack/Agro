import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/agro_ui.dart';
import '../data/assistant_reply.dart';

class AssistantResultCards extends StatelessWidget {
  const AssistantResultCards({
    super.key,
    required this.reply,
    required this.onOpen,
    this.opening = false,
  });
  final AssistantReply reply;
  final ValueChanged<AssistantTarget>? onOpen;
  final bool opening;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final section in reply.sections)
        TextButton.icon(
          onPressed: onOpen == null
              ? null
              : () => onOpen!(AssistantTarget.section(section)),
          icon: const Icon(Icons.chevron_right),
          label: Text(AssistantTarget.sections[section]!.$1),
        ),
      for (final product in reply.products.take(3)) ...[
        const SizedBox(height: 12),
        AgroPanel(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                product.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                product.price == null
                    ? 'Precio no informado'
                    : '\$${product.price!.toStringAsFixed(2)}${product.unit == null ? '' : '/${product.unit == 'unidad' ? 'unidad' : product.unit}'}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.primaryDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (product.phase != null)
                    AgroTag(product.phase!, multiline: true),
                  if (product.category != null)
                    AgroTag(product.category!, muted: true, multiline: true),
                  if (!product.published)
                    const AgroTag('Publicación oculta', muted: true),
                ],
              ),
              if (product.producerName != null) ...[
                const SizedBox(height: 8),
                Text(
                  product.producerName!,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (product.place != null)
                  Text(
                    product.place!,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
              ],
              if (product.distanceKm != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Aprox. ${product.distanceKm!.toStringAsFixed(1).replaceAll('.', ',')} km · en línea recta',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: onOpen == null
                        ? null
                        : () => onOpen!(product.productTarget),
                    icon: const Icon(Icons.inventory_2_outlined, size: 18),
                    label: const Text('Ver producto'),
                  ),
                  if (product.producerTarget != null)
                    TextButton.icon(
                      onPressed: onOpen == null
                          ? null
                          : () => onOpen!(product.producerTarget!),
                      icon: const Icon(Icons.storefront_outlined, size: 18),
                      label: const Text('Ver productor'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
      if (reply.products.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          'Precios publicados · Confirma disponibilidad al solicitar compra.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        TextButton.icon(
          onPressed: onOpen == null
              ? null
              : () => onOpen!(reply.catalogueTarget),
          icon: opening
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.search_rounded, size: 18),
          label: Text(
            opening
                ? 'Verificando acceso…'
                : reply.products.length == 1
                ? 'Ver este producto en el catálogo'
                : 'Ver estos ${reply.products.length} resultados en el catálogo',
          ),
        ),
      ],
    ],
  );
}
