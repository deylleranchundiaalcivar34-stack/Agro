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
      if (reply.sections.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final section in reply.sections)
                OutlinedButton.icon(
                  onPressed: onOpen == null
                      ? null
                      : () => onOpen!(AssistantTarget.section(section)),
                  icon: Icon(switch (section) {
                    'orders' => Icons.receipt_long_outlined,
                    'visits' => Icons.event_available_outlined,
                    'journeys' => Icons.route_outlined,
                    _ => Icons.inventory_2_outlined,
                  }, size: 18),
                  label: Text(AssistantTarget.sections[section]!.$1),
                ),
            ],
          ),
        ),
      for (final product in reply.products.take(3))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: AgroPanel(
            color: AppColors.background,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  product.name,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  product.price == null
                      ? 'Precio no informado'
                      : '\$${product.price!.toStringAsFixed(2)}${product.unit == null ? '' : ' / ${product.unit}'}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.primaryDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  [
                    if (product.phase != null) product.phase!,
                    if (product.category != null) product.category!,
                    if (!product.published) 'Publicación oculta',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: AppColors.textSecondary),
                ),
                if (product.producerName != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.storefront_outlined,
                          size: 18,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            [
                              product.producerName!,
                              if (product.place != null) product.place!,
                            ].join(' · '),
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (product.distanceKm != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Aprox. ${product.distanceKm!.toStringAsFixed(1).replaceAll('.', ',')} km · en línea recta',
                      style: Theme.of(context).textTheme.bodyMedium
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
                      icon: const Icon(Icons.arrow_outward_rounded, size: 18),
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
        ),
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
