import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';

import '../../../../core/network/agro_image_source.dart';
import '../../data/models/consultation_context.dart';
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
    this.organicDeliverySection,
    this.organicContext,
    this.organicContextLoading = false,
    this.organicContextError,
    this.onRetryOrganicContext,
  });

  final ContactRequest request;
  final bool responding;
  final ValueChanged<bool>? onRespond;
  final Widget? commercialDetails;
  final Widget? organicDeliverySection;
  final ConsultationContext? organicContext;
  final bool organicContextLoading;
  final String? organicContextError;
  final VoidCallback? onRetryOrganicContext;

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
    final ctx = organicContext;
    final allowsCommercial =
        request.allowsCommercialOperations &&
        (ctx?.allowsCommercialOperations ?? true);
    final organicUnavailable =
        request.isOrganic && ctx?.offerAvailable == false;
    final canAccept = !responding && !organicUnavailable;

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
            if (request.isOrganic || request.isUnknownContext) ...[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _ContextBadge(
                    label: request.isOrganic
                        ? 'Consulta orgánica'
                        : 'Contexto no compatible',
                    isOrganic: request.isOrganic,
                  ),
                  if (request.isOrganic && ctx?.offerAvailable != null)
                    _AvailabilityBadge(
                      offerAvailable: ctx!.offerAvailable == true,
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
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
            const SizedBox(height: 6),
            Text(request.initialMessage),
            const SizedBox(height: 6),
            if (date != null)
              Text(
                request.isOrganic
                    ? 'Consulta orgánica · ${ChatTimestampFormatter.listLabel(date)}'
                    : request.isUnknownContext
                    ? 'Consulta · ${ChatTimestampFormatter.listLabel(date)}'
                    : 'Consulta de producto · ${ChatTimestampFormatter.listLabel(date)}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.textSecondary),
              ),
            if (request.isOrganic) ...[
              const SizedBox(height: 8),
              _OrganicStatusBanner(
                request: request,
                contextData: ctx,
                loading: organicContextLoading,
                error: organicContextError,
                onRetry: onRetryOrganicContext,
              ),
            ] else if (request.isUnknownContext) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Esta solicitud pertenece a un contexto no reconocido. Las operaciones comerciales permanecen bloqueadas.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.textSecondary),
                ),
              ),
            ],
            if (allowsCommercial && commercialDetails != null)
              commercialDetails!,
            if (request.isOrganic &&
                !allowsCommercial &&
                organicDeliverySection != null)
              organicDeliverySection!,
            if (onRespond != null && request.isPending) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: responding ? null : () => onRespond!(false),
                    child: const Text('Rechazar'),
                  ),
                  FilledButton(
                    onPressed: canAccept ? () => onRespond!(true) : null,
                    child: const Text('Aceptar'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ContextBadge extends StatelessWidget {
  const _ContextBadge({required this.label, required this.isOrganic});

  final String label;
  final bool isOrganic;

  @override
  Widget build(BuildContext context) {
    final background = isOrganic
        ? AppColors.primarySurface
        : AppColors.background;
    final foreground = isOrganic
        ? AppColors.primaryDark
        : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: foreground.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isOrganic ? Icons.compost_outlined : Icons.help_outline_rounded,
            size: 14,
            color: foreground,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: foreground, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _AvailabilityBadge extends StatelessWidget {
  const _AvailabilityBadge({required this.offerAvailable});

  final bool offerAvailable;

  @override
  Widget build(BuildContext context) {
    final color = offerAvailable ? AppColors.primaryDark : AppColors.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        offerAvailable ? 'Oferta disponible' : 'Oferta ya no disponible',
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: color, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _OrganicStatusBanner extends StatelessWidget {
  const _OrganicStatusBanner({
    required this.request,
    required this.contextData,
    required this.loading,
    required this.error,
    required this.onRetry,
  });

  final ContactRequest request;
  final ConsultationContext? contextData;
  final bool loading;
  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (contextData != null) {
      final ctx = contextData!;
      if (ctx.offerAvailable == true) {
        final unitLabel = ctx.unit?.symbol ?? ctx.rawUnit?.trim();
        final qtyText = ctx.formattedAvailableOrganic;
        final availableLabel = qtyText == null
            ? null
            : unitLabel == null || unitLabel.isEmpty
            ? qtyText
            : '$qtyText $unitLabel';
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.primarySurface.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            availableLabel == null
                ? 'Oferta orgánica disponible. Acuerdo directo sin precio ni reserva automática.'
                : 'Disponibilidad orgánica actual: $availableLabel. Acuerdo directo sin precio ni reserva automática.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textPrimary,
            ),
          ),
        );
      }
      if (ctx.offerAvailable == false) {
        final message = request.isAccepted && ctx.canWrite
            ? 'Oferta ya no disponible. El historial se conserva y puedes seguir coordinando por chat.'
            : request.isPending
            ? 'Oferta ya no disponible. No se puede aceptar una consulta cuya oferta fue retirada o venció.'
            : 'Oferta ya no disponible. Se conserva el historial de esta consulta.';
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.warning.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppColors.warning.withValues(alpha: 0.35),
            ),
          ),
          child: Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      }
    }
    if (loading) {
      return Text(
        'Verificando disponibilidad de la oferta orgánica…',
        style: theme.textTheme.bodySmall?.copyWith(
          color: AppColors.textSecondary,
        ),
      );
    }
    if (error != null) {
      return Row(
        children: [
          Expanded(
            child: Text(
              error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.error,
              ),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.primarySurface.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        'Consulta de aprovechamiento orgánico sin precio ni reservas comerciales.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}
