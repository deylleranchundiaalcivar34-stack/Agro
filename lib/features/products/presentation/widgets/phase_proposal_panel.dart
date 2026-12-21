import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/phase_proposal.dart';
import '../viewmodels/phase_viewmodel.dart';
import '../viewmodels/products_viewmodel.dart';
import 'product_phase_section.dart';

/// Revisión del titular en el propio detalle del lote.
class PhaseProposalPanel extends StatefulWidget {
  const PhaseProposalPanel({
    super.key,
    required this.product,
    required this.proposalId,
    required this.onChanged,
    required this.reload,
    this.target,
    this.inventoryNotice,
  });
  final AgriculturalProduct product;
  final String proposalId;
  final PhaseTarget? target;
  final String? inventoryNotice;
  final ValueChanged<AgriculturalProduct> onChanged;
  final VoidCallback reload;
  @override
  State<PhaseProposalPanel> createState() => _PhaseProposalPanelState();
}

class _PhaseProposalPanelState extends State<PhaseProposalPanel>
    with WidgetsBindingObserver {
  late final phases = context.read<PhaseViewModel>();
  late Future<PhaseProposal> detail;
  bool working = false, marked = false;
  String? error, finished;
  PhaseProposal? displayed;
  ScrollPosition? scroll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    detail = phases.detail(widget.product.id, widget.proposalId);
  }

  @override
  void didUpdateWidget(covariant PhaseProposalPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!working &&
        (widget.product != oldWidget.product ||
            widget.proposalId != oldWidget.proposalId)) {
      displayed = null;
      error = null;
      detail = phases.detail(widget.product.id, widget.proposalId);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    scroll?.removeListener(_check);
    scroll = Scrollable.maybeOf(context)?.position;
    scroll?.addListener(_check);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    scroll?.removeListener(_check);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  // Un aviso no se lee al pulsarlo, precargar otra pestaña ni construir fuera de pantalla.
  void _check() {
    if (!mounted || marked || displayed == null) return;
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          marked ||
          ModalRoute.isCurrentOf(context) == false ||
          !TickerMode.valuesOf(context).enabled ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) return;
      final top = box.localToGlobal(Offset.zero).dy;
      if (top < 0 || top + 60 > MediaQuery.sizeOf(context).height) return;
      final proposal = displayed!;
      final alert = phases.alerts
          .where((a) => a.referenceId == proposal.id && !a.isRead)
          .firstOrNull;
      final target =
          widget.target ??
          (alert == null
              ? null
              : PhaseTarget(proposal.productId, proposal.id, alert.id));
      if (target == null ||
          target.productId != proposal.productId ||
          target.proposalId != proposal.id) {
        return;
      }
      marked = true;
      unawaited(
        phases.viewed(target, proposal).catchError((Object e) {
          if (mounted) {
            setState(
              () => error =
                  'No se pudo guardar la lectura. Actualiza para reintentar.',
            );
          }
        }),
      );
    });
  }

  Future<DateTime?> _date(bool harvest) async {
    final today = phaseToday();
    final initial = harvest ? today : today.add(const Duration(days: 1));
    final policy = !harvest && widget.product.isPresale
        ? await phases.preorderPolicy()
        : null;
    if (!mounted) return null;
    return showDatePicker(
      context: context,
      initialDate: initial,
      currentDate: today,
      firstDate: harvest ? DateTime(1) : initial,
      lastDate: harvest
          ? today
          : policy?.lastDate(today) ?? DateTime(9999, 12, 31),
      helpText: harvest
          ? 'Fecha real de cosecha'
          : widget.product.isPresale
          ? 'Nueva disponibilidad estimada'
          : 'Volver a evaluar el lote',
      builder: (context, child) => Localizations.override(
        context: context,
        locale: const Locale('es', 'EC'),
        delegates: GlobalMaterialLocalizations.delegates,
        child: child!,
      ),
    );
  }

  // La fecha física se envía en la misma operación de aceptación que cantidad y precio.
  Future<void> _act(PhaseProposal proposal, PhaseAction action) async {
    if (working) return;
    setState(() {
      working = true;
      error = null;
    });
    final product = widget.product;
    try {
      if (action == PhaseAction.accept) {
        final harvest = proposal.needsHarvest ? await _date(true) : null;
        if (!mounted || (proposal.needsHarvest && harvest == null)) return;
        final updated = await showPhaseApproval(context, product, (
          quantity,
          price,
        ) {
          if (!mounted ||
              widget.inventoryNotice != null ||
              widget.product != product) {
            throw StateError('Revisar inventario');
          }
          return phases.decide(proposal, product, action, {
            'p_confirmado': true,
            'p_cantidad': ?quantity,
            'p_precio': ?price,
            if (quantity != null) 'p_unidad': product.unit!.value,
            if (harvest != null) 'p_fecha_real': phaseDate(harvest),
          });
        });
        if (updated != null && mounted) {
          widget.onChanged(updated);
          unawaited(
            context.read<ProductsViewModel>().refreshInventoryProducts(),
          );
        }
        return;
      }
      final args = <String, dynamic>{};
      DateTime? postponedDay;
      if (action == PhaseAction.postpone) {
        final day = await _date(false);
        if (!mounted || day == null) return;
        postponedDay = day;
        args['p_proxima_fecha'] = phaseDate(day);
      } else {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('¿Rechazar la propuesta?'),
            content: const Text(
              'El lote conservará su fase. No se repetirá la sugerencia mientras las condiciones sigan iguales.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Rechazar propuesta'),
              ),
            ],
          ),
        );
        if (!mounted || ok != true) return;
      }
      await phases.decide(proposal, product, action, args);
      if (mounted) {
        if (product.isPresale && action == PhaseAction.postpone) {
          widget.reload();
        }
        setState(
          () => finished = action == PhaseAction.reject
              ? 'Propuesta rechazada'
              : product.isPresale
              ? 'Disponibilidad reprogramada: ${formatPhaseDateEs(postponedDay!)}'
              : 'Propuesta pospuesta hasta ${formatPhaseDateEs(postponedDay!)}',
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = PhaseViewModel.message(e));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<PhaseViewModel>();
    final current = ModalRoute.isCurrentOf(context);
    final enabled = TickerMode.valuesOf(context).enabled;
    if (!phases.owns(widget.product.producerId)) return const SizedBox.shrink();
    return FutureBuilder<PhaseProposal>(
      future: detail,
      builder: (context, snap) {
        final proposal = snap.data;
        if (!snap.hasError && proposal == null) {
          return const LinearProgressIndicator();
        }
        if (proposal != null && current != false && enabled) {
          displayed = proposal;
          _check();
        }
        final valid = proposal != null && proposal.matches(widget.product);
        final blocked = working || phases.busy(widget.proposalId);
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: AgroPanel(
            color: AppColors.primarySurface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Propuesta de fase',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (proposal == null)
                  Text(PhaseViewModel.message(snap.error!))
                else if (finished != null)
                  Text(finished!)
                else ...[
                  Text('${widget.product.phaseName} → ${proposal.targetLabel}'),
                  const SizedBox(height: 6),
                  Text(proposal.reason),
                  if (proposal.harvest != null)
                    Text(
                      'Cosecha real: ${formatPhaseDateTextEs(proposal.harvest!)}',
                    ),
                  if (proposal.state != 'pendiente')
                    Text(
                      proposal.state == 'pospuesta' &&
                              proposal.data['proxima_evaluacion_en'] != null
                          ? 'Propuesta pospuesta hasta ${formatPhaseDateTextEs(proposal.data['proxima_evaluacion_en'].toString())}'
                          : 'Propuesta ${proposal.state}',
                    ),
                  if (proposal.state == 'obsoleta' &&
                      proposal.obsoleteReason != null)
                    Text(proposal.obsoleteReason!),
                  if (proposal.blockers.isNotEmpty)
                    for (final reason in proposal.blockers)
                      Text('• ${PhaseProposal.blockerLabel(reason)}'),
                  if (!valid && proposal.state == 'pendiente')
                    const Text(
                      'Revisa el saldo y las condiciones actuales del lote antes de continuar.',
                    ),
                  if (widget.inventoryNotice != null)
                    Text(widget.inventoryNotice!),
                  if (valid)
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: blocked || widget.inventoryNotice != null
                              ? null
                              : () => _act(proposal, PhaseAction.accept),
                          child: Text(
                            proposal.needsHarvest
                                ? 'Confirmar cosecha y revisar'
                                : 'Aceptar propuesta',
                          ),
                        ),
                        TextButton(
                          onPressed: blocked
                              ? null
                              : () => _act(proposal, PhaseAction.postpone),
                          child: Text(
                            widget.product.isPresale
                                ? 'Reprogramar fecha'
                                : 'Posponer',
                          ),
                        ),
                        TextButton(
                          onPressed: blocked
                              ? null
                              : () => _act(proposal, PhaseAction.reject),
                          child: const Text('Rechazar'),
                        ),
                      ],
                    ),
                ],
                if (error != null)
                  Text(error!, style: const TextStyle(color: AppColors.error)),
                if ((!valid || error != null) && finished == null)
                  TextButton(
                    onPressed: blocked ? null : widget.reload,
                    child: const Text('Actualizar producto'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
