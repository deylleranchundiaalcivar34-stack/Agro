import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/organic_offer.dart';
import 'product_card.dart' show imagenProducto;
import 'product_status_badge.dart';

/// Botón `Consultar por chat` en tarjetas públicas de aprovechamiento orgánico.
class OrganicChatConsultButton extends StatelessWidget {
  const OrganicChatConsultButton({
    super.key,
    this.onPressed,
    this.disabledCaption,
  });

  final VoidCallback? onPressed;
  final String? disabledCaption;

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textSecondary, height: 1.2);
    final caption = onPressed == null ? disabledCaption?.trim() : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.chat_bubble_outline, size: 18),
          label: const Text(
            'Consultar por chat',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          ),
        ),
        if (caption != null && caption.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: textStyle,
          ),
        ],
      ],
    );
  }
}

/// Tarjeta pública de aprovechamiento orgánico (`agro_listar_ofertas_organicas`).
/// Muestra exclusivamente nombre, fotografía, cantidad, unidad y zona aproximada.
class OrganicOfferCard extends StatelessWidget {
  static const purposeNotice =
      'Aprovechamiento responsable. No se anuncia para consumo.';
  const OrganicOfferCard({
    super.key,
    required this.offer,
    this.imageHeight = 150,
    this.onConsultChat,
    this.disabledCaption,
  });

  final OrganicOffer offer;
  final double imageHeight;
  final VoidCallback? onConsultChat;
  final String? disabledCaption;

  static TextStyle? _bodyStyle(TextTheme theme) =>
      theme.bodyMedium?.copyWith(fontSize: 12, height: 1.25);
  static TextStyle? _titleStyle(TextTheme theme) =>
      theme.titleMedium?.copyWith(fontSize: 14, height: 1.2);

  static double heightFor(
    BuildContext context,
    OrganicOffer offer, {
    required double width,
    required double imageHeight,
    String? disabledCaption,
  }) {
    final theme = Theme.of(context).textTheme;
    final body = _bodyStyle(theme);
    final title = _titleStyle(theme);
    final noteStyle = theme.bodySmall?.copyWith(height: 1.2);
    double textHeight(
      String text,
      TextStyle? style,
      int? lines, {
      double inset = 0,
    }) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: lines,
        ellipsis: lines == null ? null : '…',
      )..layout(maxWidth: (width - 20 - inset).clamp(1, double.infinity));
      final height = painter.height;
      painter.dispose();
      return height;
    }

    var height =
        imageHeight +
        20 +
        textHeight(
          'Aprovechamiento orgánico',
          body?.copyWith(fontWeight: FontWeight.w700),
          null,
          inset: 14,
        ) +
        10 +
        6 +
        textHeight(
          offer.name,
          title?.copyWith(fontWeight: FontWeight.w700),
          2,
        ) +
        4 +
        textHeight('Disponible: ${offer.quantityWithUnit}', body, 2) +
        4 +
        textHeight(purposeNotice, body, null) +
        10 +
        46;
    final trimmedCaption = disabledCaption?.trim();
    if (trimmedCaption != null && trimmedCaption.isNotEmpty) {
      height += 4 + textHeight(trimmedCaption, noteStyle, 2);
    }
    if (offer.displayZone case final zone?) {
      height += 4 + textHeight('Zona: $zone', body, 2);
    }
    return height.ceilToDouble() + 14;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final body = _bodyStyle(theme);
    final title = _titleStyle(theme);
    final zone = offer.displayZone;

    return Material(
      color: AppColors.surface,
      borderRadius: AgroUi.corners,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: AgroUi.corners,
          border: Border.all(color: AppColors.divider.withValues(alpha: .7)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(18),
              ),
              child: Container(
                height: imageHeight,
                color: AppColors.primarySurface,
                child: imagenProducto(offer.photoUrl, height: imageHeight),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ProductStatusBadge('Aprovechamiento orgánico', style: body),
                    const SizedBox(height: 6),
                    Text(
                      offer.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: title?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Disponible: ${offer.quantityWithUnit}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: body?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(purposeNotice, style: body),
                    if (zone != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Zona: $zone',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: body?.copyWith(color: AppColors.textSecondary),
                      ),
                    ],
                    const Spacer(),
                    OrganicChatConsultButton(
                      onPressed: onConsultChat,
                      disabledCaption: disabledCaption,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
