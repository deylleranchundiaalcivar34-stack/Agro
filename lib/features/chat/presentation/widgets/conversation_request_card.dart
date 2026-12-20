import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/network/agro_image_source.dart';
import '../../data/models/contact_request.dart';
import '../../utils/chat_timestamp_formatter.dart';

/// Presenta una consulta de contacto con acciones exclusivas del destinatario.
class ConversationRequestCard extends StatelessWidget {
  const ConversationRequestCard({
    super.key,
    required this.request,
    this.responding = false,
    this.onRespond,
    this.commercialDetails,
  });

  final ContactRequest request;
  final bool responding;
  final ValueChanged<bool>? onRespond;
  final Widget? commercialDetails;

  @override
  Widget build(BuildContext context) {
    final amount = request.quantity == request.quantity.roundToDouble()
        ? request.quantity.toStringAsFixed(0)
        : request.quantity.toString();
    final unit = request.productUnit?.trim();
    final date = request.createdAt;
    final photo = request.photoUrl;
    final status = switch (request.status) {
      'aceptada' => 'Aceptada',
      'rechazada' => 'Rechazada',
      _ => 'Pendiente',
    };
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
                        request.productName,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        unit == null || unit.isEmpty ? amount : '$amount $unit',
                      ),
                    ],
                  ),
                ),
                Chip(label: Text(status)),
              ],
            ),
            Text(request.initialMessage),
            const SizedBox(height: 4),
            if (date != null)
              Text(
                'Consulta de producto · ${ChatTimestampFormatter.listLabel(date)}',
              ),
            ?commercialDetails,
            if (onRespond != null && request.isPending)
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: responding ? null : () => onRespond!(false),
                    child: const Text('Rechazar'),
                  ),
                  FilledButton(
                    onPressed: responding ? null : () => onRespond!(true),
                    child: const Text('Aceptar'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
