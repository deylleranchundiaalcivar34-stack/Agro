import '../../../../core/widgets/agro_feedback.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/organic_offer.dart';
import '../../data/models/product_quantity.dart';
import '../../data/models/product_unit.dart';
import '../viewmodels/organic_offers_viewmodel.dart';
import '../viewmodels/products_viewmodel.dart';
import 'organic_recommendations.dart';

/// Abre la gestión de oferta orgánica como hoja modal desde Mis publicaciones.
Future<void> showOrganicOfferManagementSheet(
  BuildContext context, {
  required AgriculturalProduct product,
  OrganicOfferDetailViewModel? viewModel,
  bool? organicEnabled,
}) async {
  final vm = context.read<ProductsViewModel>();
  final enabled = organicEnabled ?? vm.organicEnabled;
  if (!enabled) return;
  final ownVm = viewModel == null
      ? vm.createOrganicDetailViewModel(product, enabledOverride: enabled)
      : null;
  final effectiveVm = viewModel ?? ownVm!;
  if (ownVm != null) unawaited(effectiveVm.load());

  try {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.background,
      builder: (sheetContext) => ChangeNotifierProvider<ProductsViewModel>.value(
        value: vm,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      product.name,
                      style: Theme.of(sheetContext).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OrganicOfferManagementPanel(
                product: product,
                viewModel: effectiveVm,
                onShowRecommendations: () {
                  unawaited(
                    showModalBottomSheet<void>(
                      context: sheetContext,
                      useSafeArea: true,
                      isScrollControlled: true,
                      builder: (_) =>
                          ChangeNotifierProvider<ProductsViewModel>.value(
                            value: vm,
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(20),
                              child: OrganicRecommendations(
                                categoryId: product.categoryId,
                              ),
                            ),
                          ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  } finally {
    ownVm?.dispose();
  }
}

/// Panel privado del productor para conciliar, ofrecer o retirar un lote orgánico.
class OrganicOfferManagementPanel extends StatelessWidget {
  const OrganicOfferManagementPanel({
    super.key,
    required this.product,
    required this.viewModel,
    this.onShowRecommendations,
  });

  final AgriculturalProduct product;
  final OrganicOfferDetailViewModel viewModel;
  final VoidCallback? onShowRecommendations;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final availability = viewModel.availability;
        final error = viewModel.error;
        final busy = viewModel.busy;
        final isActiveOffer = availability?.visible == true;
        final isConsentedWithBlocker =
            availability?.active == true && availability?.visible != true;

        return AgroPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Oferta de aprovechamiento orgánico',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Actualizar estado orgánico',
                    onPressed: busy ? null : () => viewModel.load(force: true),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Chip(
                    avatar: Icon(
                      isActiveOffer
                          ? Icons.campaign_outlined
                          : Icons.lock_outline,
                      size: 18,
                      color: isActiveOffer
                          ? AppColors.primaryDark
                          : AppColors.textSecondary,
                    ),
                    backgroundColor: isActiveOffer
                        ? AppColors.primarySurface
                        : AppColors.surface,
                    label: Text(
                      availability == null
                          ? 'Estado privado'
                          : isActiveOffer
                          ? 'Oferta orgánica activa'
                          : isConsentedWithBlocker
                          ? 'Consentimiento pausado'
                          : 'Privada (sin oferta activa)',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: isActiveOffer
                            ? AppColors.primaryDark
                            : AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const Chip(label: Text('Fuera del catálogo comercial')),
                ],
              ),
              const SizedBox(height: 10),
              if (busy) const LinearProgressIndicator(minHeight: 3),
              if (viewModel.loading && availability == null) ...[
                const SizedBox(height: 12),
                const Text('Consultando disponibilidad orgánica acreditada…'),
              ] else if (availability != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Disponibilidad orgánica acreditada: '
                  '${availability.availableWithUnit}',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (availability.origin ==
                    OrganicAvailabilityOrigin.conciliacion)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'Origen: conciliación física inicial del lote histórico.',
                    ),
                  )
                else if (availability.origin ==
                    OrganicAvailabilityOrigin.destinoOrganico)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'Origen: destino orgánico registrado en el libro de inventario.',
                    ),
                  ),
                if (availability.requiresReconciliation) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      'Este lote histórico registra ${ProductQuantity.format(availability.registered)} '
                      '${availability.unit?.symbol ?? availability.rawUnit ?? ''} en catálogo '
                      'comercial, pero no tiene movimientos de inventario. Confirma '
                      'explícitamente cuánta cantidad física orgánica real queda antes de ofrecerlo.',
                    ),
                  ),
                ],
                if (!availability.requiresReconciliation &&
                    availability.reasonLabel != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.divider),
                    ),
                    child: Text(availability.reasonLabel!),
                  ),
                ],
              ],
              if (error != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        error.message,
                        style: const TextStyle(color: AppColors.error),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => viewModel.load(force: true),
                        child: const Text('Actualizar estado'),
                      ),
                    ],
                  ),
                ),
              ],
              if (availability != null) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (availability.requiresReconciliation)
                      FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () => _handleReconcile(context, availability),
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('Registrar cantidad orgánica real'),
                      ),
                    if (availability.canOffer) ...[
                      Builder(
                        builder: (context) {
                          final wasOfferedBefore =
                              availability.revision >
                              (availability.origin ==
                                      OrganicAvailabilityOrigin.conciliacion
                                  ? 1
                                  : 0);
                          return FilledButton.icon(
                            onPressed: busy
                                ? null
                                : () => _confirmAndRun(
                                    context,
                                    title: wasOfferedBefore
                                        ? 'Reactivar oferta orgánica'
                                        : 'Ofrecer en aprovechamiento orgánico',
                                    message:
                                        'Solo se mostrará nombre, fotografía, cantidad orgánica '
                                        '(${availability.availableWithUnit}) y tu zona aproximada a '
                                        'compradores y productores autenticados. El lote seguirá oculto '
                                        'del catálogo comercial y sin precio.',
                                    confirmLabel: wasOfferedBefore
                                        ? 'Reactivar oferta'
                                        : 'Ofrecer producto',
                                    action: viewModel.offer,
                                    successMessage: wasOfferedBefore
                                        ? 'Oferta orgánica reactivada.'
                                        : 'Oferta orgánica publicada.',
                                  ),
                            icon: const Icon(Icons.eco_outlined),
                            label: Text(
                              wasOfferedBefore
                                  ? 'Reactivar oferta'
                                  : 'Ofrecer producto',
                            ),
                          );
                        },
                      ),
                    ],
                    if (availability.canWithdraw)
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => _confirmAndRun(
                                context,
                                title: 'Retirar oferta orgánica',
                                message:
                                    'La oferta dejará de mostrarse para nuevas consultas, '
                                    'pero conservarás este producto y las conversaciones ya aceptadas.',
                                confirmLabel: 'Retirar oferta',
                                action: viewModel.withdraw,
                                successMessage: 'Oferta orgánica retirada.',
                              ),
                        icon: const Icon(Icons.visibility_off_outlined),
                        label: const Text('Retirar oferta'),
                      ),
                    if (onShowRecommendations != null)
                      TextButton.icon(
                        onPressed: onShowRecommendations,
                        icon: const Icon(Icons.compost_outlined),
                        label: const Text('Ver recomendaciones'),
                      ),
                  ],
                ),
              ] else if (!busy && error == null) ...[
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => viewModel.load(force: true),
                  child: const Text('Consultar disponibilidad orgánica'),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmAndRun(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    required Future<bool> Function() action,
    required String successMessage,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final ok = await action();
    if (ok && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showAgroSnackBar(SnackBar(content: Text(successMessage)));
    }
  }

  Future<void> _handleReconcile(
    BuildContext context,
    OrganicAvailability availability,
  ) async {
    final unit = availability.unit ?? product.unit;
    final confirmedQuantity = await showDialog<double>(
      context: context,
      builder: (_) => _ReconcileOrganicDialog(
        registered: availability.registered,
        unit: unit,
      ),
    );
    if (confirmedQuantity == null || !context.mounted) return;
    final ok = await viewModel.reconcile(confirmedQuantity);
    if (ok && context.mounted) {
      ScaffoldMessenger.of(context).showAgroSnackBar(
        const SnackBar(
          content: Text(
            'Cantidad orgánica conciliada. El lote permanece privado.',
          ),
        ),
      );
    }
  }
}

class _ReconcileOrganicDialog extends StatefulWidget {
  const _ReconcileOrganicDialog({required this.registered, required this.unit});

  final double registered;
  final ProductUnit? unit;

  @override
  State<_ReconcileOrganicDialog> createState() =>
      _ReconcileOrganicDialogState();
}

class _ReconcileOrganicDialogState extends State<_ReconcileOrganicDialog> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.unit;
    final isIntegerUnit = unit == ProductUnit.unidad;
    return AlertDialog(
      scrollable: true,
      title: const Text('Conciliar cantidad orgánica real'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Confirma cuánta cantidad física orgánica real existe '
              '(máximo registrado: ${ProductQuantity.format(widget.registered)} '
              '${unit?.symbol ?? ''}). Si ya se agotó, ingresa 0.',
            ),
            const SizedBox(height: 8),
            const Text(
              'Esta confirmación es inicial, no altera el inventario comercial '
              'y deja la oferta privada hasta que decidas ofrecerla.',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _controller,
              keyboardType: TextInputType.numberWithOptions(
                decimal: !isIntegerUnit,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(
                  isIntegerUnit ? RegExp(r'[0-9]') : RegExp(r'[0-9.,]'),
                ),
              ],
              decoration: InputDecoration(
                labelText: 'Cantidad física orgánica (${unit?.symbol ?? ''})',
                hintText: isIntegerUnit ? 'Ej: 5' : 'Ej: 3.25',
              ),
              validator: (value) {
                final normalized = value?.trim().replaceAll(',', '.') ?? '';
                final parsed = double.tryParse(normalized);
                if (parsed == null || parsed.isNaN || !parsed.isFinite) {
                  return 'Ingresa una cantidad válida.';
                }
                if (parsed < 0 || parsed > widget.registered) {
                  return 'Debe estar entre 0 y ${ProductQuantity.format(widget.registered)}.';
                }
                if (isIntegerUnit && parsed != parsed.truncateToDouble()) {
                  return 'Ingresa un número entero para unidades.';
                }
                final decimals = normalized.split('.');
                if (decimals.length == 2 && decimals[1].length > 2) {
                  return 'Usa máximo 2 decimales.';
                }
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState?.validate() != true) return;
            final parsed = double.parse(
              _controller.text.trim().replaceAll(',', '.'),
            );
            Navigator.of(context).pop(parsed);
          },
          child: const Text('Confirmar existencia'),
        ),
      ],
    );
  }
}
