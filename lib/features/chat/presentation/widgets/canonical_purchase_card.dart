import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/agro_image_source.dart';
import '../../../products/presentation/widgets/purchase_amount_format.dart';
import '../../data/repositories/canonical_purchases_repository.dart';
import '../../data/repositories/chat_orders_repository.dart';
import '../../utils/chat_timestamp_formatter.dart';
import '../../data/models/unified_chat.dart' show ped01Enabled;
import 'chat_order_section.dart';
import '../../../../core/widgets/agro_ui.dart';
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
    final status = switch (purchase.deal.status) {
      'aceptada' => 'Aceptada',
      'rechazada' => 'Rechazada',
      'cancelada' => 'Cancelada',
      _ => 'Pendiente',
    };
    return Card(
      color: AppColors.surface,
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // La etiqueta y la ficha siguen el estilo de las solicitudes de contacto.
            AgroTag(status),
            const SizedBox(height: 8),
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
                Expanded(child: Text(purchase.name, style: theme.titleSmall)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${proposal.version == 1 ? 'Compra al precio publicado' : 'Negociación de compra'} · ${ChatTimestampFormatter.dateTimeLabel(purchase.createdAt)}',
              style: theme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
            const Divider(height: 16),
            if (purchase.deal.proposals.length > 1)
              CommercialProposalHistory(
                deal: purchase.deal,
                account: account,
                canOffer: false,
                writable: false,
                onAction: (_, _) {},
              ),
            if (purchase.deal.proposals.length == 1) ...[
              Text('Cantidad: ${proposal.quantity} ${proposal.unit.symbol}'),
              const SizedBox(height: 4),
              Text(
                'Precio unitario: ${formatPurchaseAmount(proposal.price)} ${proposal.currency}/${proposal.unit.symbol}',
              ),
              const SizedBox(height: 10),
              // El importe persistido se distingue de los datos unitarios.
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primarySurface,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${accepted ? 'Total acordado' : 'Total'}: ${formatPurchaseAmount(proposal.total)} ${proposal.currency}',
                  style: theme.titleSmall?.copyWith(
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
            ],
            if (accepted) ...[
              const SizedBox(height: 8),
              Text('Acuerdo comercial aceptado', style: theme.labelLarge),
              if (!ped01Enabled && purchase.deal.proposals.length == 1)
                const Text(
                  'Coordinen los siguientes pasos en el chat. Este acuerdo aún no confirma una reserva.',
                ),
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
                children: [
                  for (final action in purchase.actionsFor(account))
                    if (action == 'aceptar')
                      FilledButton(
                        onPressed: busy ? null : () => onAction!(action),
                        child: const Text('Aceptar compra'),
                      )
                    else if (action == 'contraofertar')
                      OutlinedButton(
                        onPressed: busy || onCounterOffer == null
                            ? null
                            : () async {
                                final terms =
                                    await showDialog<Map<String, String>>(
                                      context: context,
                                      builder: (_) => CommercialTermsDialog(
                                        name: purchase.name,
                                        unit: proposal.unit,
                                        quantity: proposal.quantity,
                                        price: proposal.price,
                                        counter: true,
                                      ),
                                    );
                                if (context.mounted && terms != null) {
                                  onCounterOffer!(terms);
                                }
                              },
                        child: const Text('Contraofertar'),
                      )
                    else
                      OutlinedButton(
                        onPressed: busy ? null : () => onAction!(action),
                        child: Text(
                          action == 'rechazar'
                              ? 'Rechazar compra'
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
