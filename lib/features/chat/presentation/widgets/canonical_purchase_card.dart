import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/network/agro_image_source.dart';
import '../../data/repositories/canonical_purchases_repository.dart';
import '../../data/repositories/chat_orders_repository.dart';
import '../../utils/chat_timestamp_formatter.dart';
import '../../data/models/unified_chat.dart' show ped01Enabled;
import 'chat_order_section.dart';
import 'commercial_terms_dialog.dart';
import 'unified_negotiation_details.dart' show CommercialProposalHistory;

/// Muestra el precio congelado y las acciones de compra, separadas del contacto.
class CanonicalPurchaseCard extends StatelessWidget {
  const CanonicalPurchaseCard({
    super.key,
    required this.purchase,
    required this.account,
    this.onAction,
    this.busy = false,
    this.ordersRepository,
    this.onCounterOffer,
  });
  final CanonicalPurchase purchase;
  final String account;
  final ValueChanged<String>? onAction;
  final bool busy;
  // La sección de pedido conserva su repositorio habitual si no se inyecta uno.
  final ChatOrdersRepository? ordersRepository;
  final ValueChanged<Map<String, String>>? onCounterOffer;

  @override
  Widget build(BuildContext context) {
    final proposal = purchase.deal.proposals.firstWhere(
      (p) => p.id == purchase.deal.currentProposalId,
    );
    final photo = purchase.photo;
    final theme = Theme.of(context).textTheme;
    final accepted = purchase.deal.status == 'aceptada';
    final published = purchase.deal.proposals
        .where((p) => p.version == 1)
        .firstOrNull
        ?.price;
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (photo != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: CachedNetworkImage(
                      imageUrl: AgroImageSource.thumbnail(
                        photo,
                        AgroImageSource.pixels(
                          48,
                          MediaQuery.devicePixelRatioOf(context),
                        ),
                      ),
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                      memCacheWidth: AgroImageSource.pixels(
                        48,
                        MediaQuery.devicePixelRatioOf(context),
                      ),
                      errorWidget: (_, _, _) => const SizedBox(
                        width: 48,
                        height: 48,
                        child: Icon(Icons.image_not_supported_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Propuesta comercial',
                        style: theme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      Text(purchase.name, style: theme.titleSmall),
                    ],
                  ),
                ),
              ],
            ),
            if (proposal.createdAt == null)
              Text(
                ChatTimestampFormatter.dateTimeLabel(purchase.createdAt),
                style: theme.bodySmall,
              ),
            CommercialProposalHistory(
              deal: purchase.deal,
              account: account,
              canOffer: false,
              writable: false,
              publishedPrice: published,
              onAction: (_, _) {},
            ),
            if (busy) ...[
              const LinearProgressIndicator(minHeight: 2),
              const Text('Enviando…'),
            ],
            if (accepted) ...[
              const SizedBox(height: 8),
              Text('Acuerdo comercial aceptado', style: theme.labelLarge),
              if (ped01Enabled)
                ChatOrderSection(
                  key: ValueKey((account, purchase.deal.id)),
                  deal: purchase.deal,
                  repository: ordersRepository,
                  account: account,
                  name: purchase.name,
                  readOnly: onAction == null,
                  isProducer: account == purchase.producer,
                  showAmounts: false,
                ),
            ],
            if (onAction != null)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final action in purchase.actionsFor(account))
                    if (action == 'aceptar')
                      FilledButton(
                        onPressed: busy ? null : () => onAction!(action),
                        child: const Text('Aceptar'),
                      )
                    else if (action == 'contraofertar')
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : onCounterOffer == null
                            ? () => onAction!('contraofertar')
                            : () async {
                                final terms = await showCommercialTermsSheet(
                                  context,
                                  name: purchase.name,
                                  unit: proposal.unit,
                                  quantity: proposal.quantity,
                                  price: proposal.price,
                                  counter: true,
                                  publishedPrice: published,
                                );
                                if (context.mounted && terms != null) {
                                  onCounterOffer!(terms);
                                }
                              },
                        child: const Text('Contraofertar'),
                      )
                    else
                      TextButton(
                        onPressed: busy ? null : () => onAction!(action),
                        child: Text(
                          action == 'rechazar'
                              ? 'Rechazar'
                              : 'Cancelar solicitud',
                        ),
                      ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
