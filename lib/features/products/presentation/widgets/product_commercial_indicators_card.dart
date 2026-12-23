import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/agricultural_type.dart';
import '../../data/models/phase_proposal.dart';
import '../viewmodels/phase_viewmodel.dart';
import 'agricultural_type_selector.dart';

String _formatShortDate(DateTime date) => formatPhaseDateEs(date);

/// Tarjeta del propietario con indicadores de fase por ingreso efectivo, origen de regla, clasificación y cosecha real.
class ProductCommercialIndicatorsCard extends StatefulWidget {
  const ProductCommercialIndicatorsCard({
    super.key,
    required this.product,
    this.enabled,
    this.proposalsEnabled,
    this.onUpdated,
  });

  final AgriculturalProduct product;
  final bool? enabled;
  final bool? proposalsEnabled;
  final VoidCallback? onUpdated;

  @override
  State<ProductCommercialIndicatorsCard> createState() =>
      _ProductCommercialIndicatorsCardState();
}

class _ProductCommercialIndicatorsCardState
    extends State<ProductCommercialIndicatorsCard> {
  ProductPeriodStatus? _status;
  RealHarvestInfo? _harvestFallback;
  AgriculturalTypeItem? _typeItem;
  bool _loading = true;
  bool _rpcUnavailable = false;
  String? _error;

  bool get _enabled => widget.enabled ?? agriculturalTypesEnabled;

  @override
  void initState() {
    super.initState();
    if (_enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load());
      });
    }
  }

  @override
  void didUpdateWidget(
    covariant ProductCommercialIndicatorsCard oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);
    if (_enabled && oldWidget.product != widget.product) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final phases = context.read<PhaseViewModel?>();
    if (phases == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _rpcUnavailable = false;
    });
    try {
      final status = await phases.inspectProductPeriod(widget.product.id);
      AgriculturalTypeItem? matched;
      if (status.referencia != null) {
        try {
          final types = await phases.listAgriculturalTypes(
            widget.product.categoryId,
          );
          matched = types
              .where((e) => e.referencia == status.referencia)
              .firstOrNull;
        } catch (_) {
          // Mantener indicador aún si la descripción de referencia no responde.
        }
      }
      if (!mounted) return;
      setState(() {
        _status = status;
        _harvestFallback = null;
        _typeItem = matched;
        _loading = false;
      });
      final syncEnabled = widget.proposalsEnabled ?? phases.proposalsActive;
      if (syncEnabled &&
          !status.isOrganicPhase &&
          status.fechaRealCosecha != null &&
          status.esCandidato &&
          !phases.pending.containsKey(widget.product.id)) {
        unawaited(
          phases.recoverProposalIfNeeded(
            widget.product.id,
            enabledOverride: syncEnabled,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      if (PhaseViewModel.isRpcUnavailable(e)) {
        // Si FASE-07.3 aún no está desplegada remotamente, conservar la consulta directa de cosecha real.
        RealHarvestInfo? harvest;
        try {
          harvest = await phases.consultHarvest(widget.product.id);
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          _status = null;
          _harvestFallback = harvest;
          _rpcUnavailable = true;
          _loading = false;
        });
        return;
      }
      if (kDebugMode) {
        debugPrint('CommercialIndicators._load error: ${e.runtimeType}');
      }
      setState(() {
        _error = PhaseViewModel.message(e);
        _loading = false;
      });
    }
  }

  Future<void> _openClassify() async {
    final changed = await showClassifyPublicationDialog(
      context,
      product: widget.product,
      enabled: _enabled,
    );
    if (!mounted || !changed) return;
    await _load();
    widget.onUpdated?.call();
  }

  Future<void> _openConfirmHarvest({
    required DateTime? currentRealDate,
    required int revision,
  }) async {
    final phases = context.read<PhaseViewModel?>();
    if (phases == null) return;
    final confirmed = await showConfirmRealHarvestDialog(
      context,
      phases: phases,
      productId: widget.product.id,
      productName: widget.product.name,
      currentRealDate: currentRealDate,
      revision: revision,
      proposalsEnabled: widget.proposalsEnabled,
    );
    if (!mounted || !confirmed) return;
    await _load();
    widget.onUpdated?.call();
  }

  Future<void> _syncNow(PhaseViewModel phases) async {
    try {
      await phases.syncMyProposals(
        enabledOverride: widget.proposalsEnabled ?? phases.proposalsActive,
      );
      if (!mounted) return;
      await _load();
      widget.onUpdated?.call();
    } catch (_) {
      // `PhaseViewModel.syncError` expone el detalle para permitir reintento.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    final phases = context.watch<PhaseViewModel?>();
    if (phases == null || !phases.owns(widget.product.producerId)) {
      return const SizedBox.shrink();
    }

    final syncEnabled = widget.proposalsEnabled ?? phases.proposalsActive;
    final hasPendingProposal = phases.pending.containsKey(widget.product.id);

    return AgroPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.timelapse_outlined, color: AppColors.primaryDark),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Estado comercial y cosecha',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Actualizar indicadores comerciales',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_loading && _status == null && _harvestFallback == null)
            const LinearProgressIndicator()
          else if (_rpcUnavailable) ...[
            const Text(
              'Los indicadores por tipo agrícola y periodo aún no están activos en el servidor.',
            ),
            if (_harvestFallback != null) ...[
              const SizedBox(height: 8),
              _buildHarvestSection(
                context,
                estimated: widget.product.estimatedHarvestDate,
                real: _harvestFallback!.realHarvestDate,
                revision: _harvestFallback!.revision,
                daysSinceHarvest: null,
                canConfirm: !widget.product.isOrganic,
              ),
            ],
          ] else if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: AppColors.error)),
            TextButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ] else if (_status case final s?) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(label: Text('Fase actual: ${_phaseLabel(s.fase)}')),
                Chip(
                  label: Text(
                    _typeItem != null
                        ? 'Tipo: ${_typeItem!.displayTypeLabel}'
                        : s.referencia != null
                        ? 'Tipo: Ref. #${s.referencia}'
                        : 'Tipo: Sin clasificar',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text('Regla efectiva: ${s.originLabel}'),
            if (!s.isOrganicPhase) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _openClassify,
                  icon: const Icon(Icons.category_outlined, size: 18),
                  label: Text(
                    s.referencia == null
                        ? 'Clasificar tipo agrícola'
                        : 'Cambiar clasificación',
                  ),
                ),
              ),
            ],
            const Divider(height: 20),
            if (s.isOrganicPhase)
              const Text(
                'En Aprovechamiento orgánico: sin contador comercial de venta.',
              )
            else if (s.isPresalePhase) ...[
              _buildPresaleStatusBanner(
                context,
                status: s,
                phases: phases,
                syncEnabled: syncEnabled,
                hasPendingProposal: hasPendingProposal,
              ),
              if (s.nextPhaseLabel != null) ...[
                const SizedBox(height: 4),
                Text('Siguiente fase: ${s.nextPhaseLabel}'),
              ],
            ] else ...[
              if (s.hasHistoryIssue)
                Text(
                  s.historyMessage!,
                  style: const TextStyle(color: AppColors.warningText),
                )
              else ...[
                if (s.ingreso != null)
                  Text('Ingreso a fase actual: ${_formatShortDate(s.ingreso!)}'),
                Text(
                  s.duracion == null
                      ? 'Duración configurada: Sin regla vigente'
                      : 'Duración configurada: ${formatDaysEs(s.duracion!)}',
                ),
                if (s.diasEnFase != null)
                  Text(
                    'Días transcurridos en fase: ${formatDaysEs(s.diasEnFase!)}',
                  ),
                if (s.diasRestantes != null)
                  Text('Días restantes: ${formatDaysEs(s.diasRestantes!)}'),
                if (s.progressFraction case final progress?) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: progress),
                ],
                if (s.fechaRevision != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Fecha estimada de revisión: ${_formatShortDate(s.fechaRevision!)}',
                  ),
                ],
                if (s.nextPhaseLabel != null)
                  Text('Siguiente fase: ${s.nextPhaseLabel}'),
              ],
            ],
            if (s.blockerMessages.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'Restricciones comerciales activas:',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              for (final reason in s.blockerMessages)
                Text(
                  '• $reason',
                  style: const TextStyle(color: AppColors.warningText),
                ),
            ],
            if (!s.isOrganicPhase ||
                s.fechaRealCosecha != null ||
                s.fechaEstimadaCosecha != null) ...[
              const Divider(height: 20),
              _buildHarvestSection(
                context,
                estimated:
                    s.fechaEstimadaCosecha ?? widget.product.estimatedHarvestDate,
                real: s.fechaRealCosecha,
                revision: s.revisionCosecha,
                daysSinceHarvest: s.diasDesdeCosecha,
                canConfirm: !s.isOrganicPhase,
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildHarvestSection(
    BuildContext context, {
    required DateTime? estimated,
    required DateTime? real,
    required int revision,
    required int? daysSinceHarvest,
    required bool canConfirm,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Cosecha real',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(
          estimated == null
              ? 'Fecha estimada de cosecha: No registrada'
              : 'Fecha estimada de cosecha: ${_formatShortDate(estimated)}',
        ),
        Text(
          real == null
              ? 'Estado de confirmación: Cosecha no confirmada'
              : 'Estado de confirmación: Confirmada (${_formatShortDate(real)})',
          style: TextStyle(
            color: real == null ? AppColors.warningText : AppColors.primaryDark,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (daysSinceHarvest != null)
          Text(
            'Antigüedad desde la cosecha: ${formatDaysEs(daysSinceHarvest)}',
          ),
        if (canConfirm) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _openConfirmHarvest(
              currentRealDate: real,
              revision: revision,
            ),
            icon: const Icon(Icons.event_available_outlined, size: 18),
            label: Text(
              real == null
                  ? 'Confirmar cosecha real'
                  : 'Corregir cosecha real',
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPresaleStatusBanner(
    BuildContext context, {
    required ProductPeriodStatus status,
    required PhaseViewModel phases,
    required bool syncEnabled,
    required bool hasPendingProposal,
  }) {
    if (status.fechaRealCosecha == null) {
      return const Text(
        'Fase de Preventa: confirma la cosecha real cuando el lote esté listo para pasar a Venta directa.',
      );
    }
    final harvestDateText = _formatShortDate(status.fechaRealCosecha!);
    final String summary;
    if (hasPendingProposal) {
      summary =
          'Cosecha real confirmada ($harvestDateText). Ya tienes una propuesta disponible arriba para pasar a Venta directa.';
    } else if (status.blockerMessages.isNotEmpty) {
      summary =
          'Cosecha real confirmada ($harvestDateText). Resuelve las restricciones activas para habilitar la propuesta a Venta directa.';
    } else if (status.esCandidato) {
      summary = syncEnabled
          ? 'Cosecha real confirmada ($harvestDateText). El lote cumple condiciones para Venta directa; sincroniza para revisar la propuesta o aguarda la evaluación programada.'
          : 'Cosecha real confirmada ($harvestDateText). El lote cumple condiciones para pasar a Venta directa.';
    } else {
      summary =
          'Cosecha real confirmada ($harvestDateText). Pendiente de evaluación comercial para pasar a Venta directa.';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(summary),
        if (syncEnabled &&
            !hasPendingProposal &&
            status.blockerMessages.isEmpty) ...[
          if (phases.syncError != null) ...[
            const SizedBox(height: 6),
            Text(
              'Cosecha guardada. No se pudo sincronizar la propuesta (${phases.syncError})',
              style: const TextStyle(color: AppColors.error),
            ),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('sync-proposals-retry-button'),
            onPressed: phases.syncing ? null : () => _syncNow(phases),
            icon: phases.syncing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_outlined, size: 18),
            label: Text(
              phases.syncing
                  ? 'Sincronizando propuesta...'
                  : phases.syncError != null
                  ? 'Reintentar sincronización'
                  : 'Buscar propuesta disponible',
            ),
          ),
        ],
      ],
    );
  }

  String _phaseLabel(String raw) => switch (raw.trim().toLowerCase()) {
    'preventa' => 'Preventa',
    'venta directa' => 'Venta directa',
    'canales alternativos' => 'Canales alternativos',
    'aprovechamiento orgánico' => 'Aprovechamiento orgánico',
    _ => raw,
  };
}

/// Diálogo independiente para confirmar o corregir `fecha_real_cosecha` sin forzar transición de fase.
Future<bool> showConfirmRealHarvestDialog(
  BuildContext context, {
  required PhaseViewModel phases,
  required String productId,
  required String productName,
  required DateTime? currentRealDate,
  required int revision,
  bool? proposalsEnabled,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ConfirmRealHarvestDialog(
      phases: phases,
      productId: productId,
      productName: productName,
      currentRealDate: currentRealDate,
      revision: revision,
      proposalsEnabled: proposalsEnabled,
    ),
  );
  return result == true;
}

class _ConfirmRealHarvestDialog extends StatefulWidget {
  const _ConfirmRealHarvestDialog({
    required this.phases,
    required this.productId,
    required this.productName,
    required this.currentRealDate,
    required this.revision,
    this.proposalsEnabled,
  });

  final PhaseViewModel phases;
  final String productId;
  final String productName;
  final DateTime? currentRealDate;
  final int revision;
  final bool? proposalsEnabled;

  @override
  State<_ConfirmRealHarvestDialog> createState() =>
      _ConfirmRealHarvestDialogState();
}

class _ConfirmRealHarvestDialogState extends State<_ConfirmRealHarvestDialog> {
  final _reasonController = TextEditingController();
  late DateTime _selectedDate = widget.currentRealDate ?? phaseToday();
  RealHarvestInfo? _savedHarvest;
  bool _saving = false;
  String? _error;
  String? _syncError;

  bool get _isCorrection =>
      _savedHarvest != null || widget.revision > 0 || widget.currentRealDate != null;
  bool get _syncEnabled =>
      widget.proposalsEnabled ?? widget.phases.proposalsActive;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = phaseToday();
    final chosen = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isAfter(today) ? today : _selectedDate,
      currentDate: today,
      firstDate: DateTime(2020),
      lastDate: today,
      helpText: 'Fecha real de cosecha',
      builder: (ctx, child) => Localizations.override(
        context: ctx,
        locale: const Locale('es', 'EC'),
        delegates: GlobalMaterialLocalizations.delegates,
        child: child!,
      ),
    );
    if (chosen != null && mounted) {
      setState(() {
        _selectedDate = DateTime(chosen.year, chosen.month, chosen.day);
        _error = null;
      });
    }
  }

  Future<void> _performSync() async {
    try {
      await widget.phases.syncMyProposals(enabledOverride: _syncEnabled);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _syncError = PhaseViewModel.message(e);
      });
    }
  }

  Future<void> _retrySyncOnly() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _syncError = null;
    });
    await _performSync();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (_savedHarvest != null) {
      await _retrySyncOnly();
      return;
    }
    if (_isCorrection) {
      if (widget.currentRealDate != null &&
          phaseDate(_selectedDate) == phaseDate(widget.currentRealDate!)) {
        setState(
          () => _error = 'Selecciona una fecha diferente para corregir la cosecha.',
        );
        return;
      }
      if (_reasonController.text.trim().isEmpty) {
        setState(
          () => _error = 'Ingresa el motivo de corrección de la fecha real.',
        );
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
      _syncError = null;
    });
    try {
      final info = await widget.phases.confirmHarvest(
        productId: widget.productId,
        realHarvestDate: _selectedDate,
        expectedRevision: widget.revision,
        reason: _isCorrection ? _reasonController.text.trim() : null,
      );
      if (!mounted) return;
      _savedHarvest = info;
      if (!_syncEnabled) {
        Navigator.of(context).pop(true);
        return;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = PhaseViewModel.message(e);
      });
      return;
    }

    await _performSync();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      title: Text(
        _savedHarvest != null
            ? 'Cosecha guardada'
            : _isCorrection
            ? 'Corregir cosecha real'
            : 'Confirmar cosecha real',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.productName),
          const SizedBox(height: 8),
          if (_savedHarvest case final saved?) ...[
            AgroPanel(
              color: AppColors.primarySurface,
              child: Text(
                'La cosecha real (${formatPhaseDateEs(saved.realHarvestDate ?? _selectedDate)}) ya quedó registrada sin cambiar automáticamente la fase.',
              ),
            ),
            if (_syncError != null) ...[
              const SizedBox(height: 10),
              Text(
                'No pudimos sincronizar la propuesta comercial (${_syncError!}). Puedes reintentar la sincronización sin volver a guardar la cosecha.',
                style: const TextStyle(color: AppColors.error),
              ),
            ],
          ] else ...[
            const Text(
              'Este registro confirma únicamente la fecha física de cosecha sin cambiar automáticamente de fase comercial.',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const ValueKey('real-harvest-date-button'),
              onPressed: _saving ? null : _pickDate,
              icon: const Icon(Icons.calendar_today_outlined, size: 18),
              label: Text('Fecha real: ${formatPhaseDateEs(_selectedDate)}'),
            ),
            if (_isCorrection) ...[
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('real-harvest-reason'),
                controller: _reasonController,
                enabled: !_saving,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Motivo de corrección',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppColors.error)),
            ],
          ],
        ],
      ),
      actions: [
        if (_savedHarvest != null) ...[
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(true),
            child: const Text('Cerrar'),
          ),
          FilledButton(
            onPressed: _saving ? null : _retrySyncOnly,
            child: Text(
              _saving ? 'Sincronizando...' : 'Reintentar sincronización',
            ),
          ),
        ] else ...[
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: Text(_saving ? 'Guardando...' : 'Guardar cosecha real'),
          ),
        ],
      ],
    ),
  );
}
