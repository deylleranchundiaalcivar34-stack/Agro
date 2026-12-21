import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/agricultural_type.dart';
import '../../data/models/phase_proposal.dart';
import '../viewmodels/phase_viewmodel.dart';

/// Selector reutilizable de tipo agrícola filtrado por categoría, compatible con alias y sin reconocimiento automático obligatorio.
class AgriculturalTypeSelector extends StatefulWidget {
  const AgriculturalTypeSelector({
    super.key,
    required this.categoryId,
    required this.selectedReferenceId,
    required this.onChanged,
    this.enabled,
    this.readOnly = false,
    this.helperText,
    this.clearIncompatibleOnLoad = true,
  });

  final int? categoryId;
  final int? selectedReferenceId;
  final ValueChanged<AgriculturalTypeItem?> onChanged;
  final bool? enabled;
  final bool readOnly;
  final String? helperText;
  final bool clearIncompatibleOnLoad;

  @override
  State<AgriculturalTypeSelector> createState() =>
      _AgriculturalTypeSelectorState();
}

class _AgriculturalTypeSelectorState extends State<AgriculturalTypeSelector> {
  final _searchController = TextEditingController();
  List<AgriculturalTypeItem> _items = const [];
  bool _loading = false;
  bool _unavailable = false;
  String? _error;
  int? _loadedCategoryId;
  int _requestId = 0;

  bool get _featureEnabled => widget.enabled ?? agriculturalTypesEnabled;

  @override
  void initState() {
    super.initState();
    if (_featureEnabled && widget.categoryId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadTypes());
      });
    }
  }

  @override
  void didUpdateWidget(covariant AgriculturalTypeSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_featureEnabled) return;
    if (widget.categoryId != oldWidget.categoryId) {
      _searchController.clear();
      if (widget.categoryId == null) {
        setState(() {
          _items = const [];
          _loadedCategoryId = null;
          _error = null;
        });
      } else {
        unawaited(_loadTypes());
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadTypes() async {
    final categoryId = widget.categoryId;
    final phases = context.read<PhaseViewModel?>();
    if (categoryId == null || phases == null) return;
    final req = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
      _unavailable = false;
    });
    try {
      final list = await phases.listAgriculturalTypes(categoryId);
      if (!mounted || req != _requestId) return;
      final validCurrent =
          widget.selectedReferenceId == null ||
          list.any((e) => e.referencia == widget.selectedReferenceId);
      setState(() {
        _items = list;
        _loadedCategoryId = categoryId;
        _loading = false;
      });
      if (!validCurrent && widget.clearIncompatibleOnLoad) {
        widget.onChanged(null);
      }
    } catch (e) {
      if (!mounted || req != _requestId) return;
      setState(() {
        _loading = false;
        _unavailable = PhaseViewModel.isRpcUnavailable(e);
        _error = _unavailable ? null : PhaseViewModel.message(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_featureEnabled) return const SizedBox.shrink();
    final phases = context.watch<PhaseViewModel?>();
    if (phases == null) return const SizedBox.shrink();

    if (widget.categoryId == null) {
      return const AgroPanel(
        child: Text(
          'Selecciona primero una categoría para elegir el tipo agrícola (opcional).',
        ),
      );
    }

    if (_unavailable) {
      return const AgroPanel(
        child: Text(
          'La clasificación por tipo agrícola aún no está disponible en el servidor. Puedes continuar publicando con normalidad.',
        ),
      );
    }

    final query = _searchController.text;
    final selected = widget.selectedReferenceId == null
        ? null
        : _items
              .where((e) => e.referencia == widget.selectedReferenceId)
              .firstOrNull;
    final options = _items
        .where(
          (item) =>
              (item.asignable || item.referencia == widget.selectedReferenceId) &&
              item.matchesQuery(query),
        )
        .toList();

    return AgroPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.grass_outlined, color: AppColors.primaryDark),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tipo agrícola (opcional)',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (selected != null && !widget.readOnly)
                TextButton(
                  onPressed: () => widget.onChanged(null),
                  child: const Text('Quitar'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            widget.helperText ??
                'El nombre visible de tu publicación sigue siendo libre. Clasificar tu lote permite aplicar las reglas del tipo correspondiente.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          if (_loading && _loadedCategoryId != widget.categoryId)
            const LinearProgressIndicator()
          else if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: AppColors.error)),
            TextButton.icon(
              onPressed: _loadTypes,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ] else ...[
            TextField(
              key: const ValueKey('agricultural-type-search'),
              controller: _searchController,
              enabled: !widget.readOnly,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                labelText: 'Buscar tipo o referencia aprobada',
                hintText: 'Ej. papa chola, tomate riñón',
                border: const OutlineInputBorder(),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Limpiar búsqueda',
                        onPressed: () => setState(() => _searchController.clear()),
                        icon: const Icon(Icons.clear),
                      ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Text(
              selected == null
                  ? 'Seleccionado: Sin clasificar'
                  : 'Seleccionado: ${selected.displayTypeLabel}'
                        '${selected.asignable ? '' : ' (referencia desactivada conservada)'}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            if (options.isEmpty)
              const Text('No hay tipos agrícolas aprobados con esa búsqueda.')
            else
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('Sin clasificar'),
                    selected: widget.selectedReferenceId == null,
                    onSelected: widget.readOnly
                        ? null
                        : (_) => widget.onChanged(null),
                  ),
                  for (final item in options)
                    ChoiceChip(
                      label: Text(
                        item.asignable
                            ? item.displayLabel
                            : '${item.displayLabel} (inactiva)',
                      ),
                      selected: widget.selectedReferenceId == item.referencia,
                      onSelected: widget.readOnly ||
                              (!item.asignable &&
                                  widget.selectedReferenceId != item.referencia)
                          ? null
                          : (_) => widget.onChanged(item),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

/// Diálogo para clasificar o corregir la clasificación de una publicación existente conservando contadores.
Future<bool> showClassifyPublicationDialog(
  BuildContext context, {
  required AgriculturalProduct product,
  bool? enabled,
}) async {
  final phases = context.read<PhaseViewModel?>();
  if (phases == null) return false;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ClassifyPublicationDialog(
      product: product,
      phases: phases,
      enabled: enabled ?? agriculturalTypesEnabled,
    ),
  );
  return result == true;
}

class _ClassifyPublicationDialog extends StatefulWidget {
  const _ClassifyPublicationDialog({
    required this.product,
    required this.phases,
    required this.enabled,
  });

  final AgriculturalProduct product;
  final PhaseViewModel phases;
  final bool enabled;

  @override
  State<_ClassifyPublicationDialog> createState() =>
      _ClassifyPublicationDialogState();
}

class _ClassifyPublicationDialogState
    extends State<_ClassifyPublicationDialog> {
  ProductPeriodStatus? _status;
  int? _selectedReferenceId;
  int _revision = 0;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadCurrent());
    });
  }

  Future<void> _loadCurrent() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await widget.phases.inspectProductPeriod(widget.product.id);
      if (!mounted) return;
      setState(() {
        _status = status;
        _selectedReferenceId = status.referencia;
        _revision = status.revision;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = PhaseViewModel.isRpcUnavailable(e)
            ? 'La clasificación todavía no está disponible en el servidor.'
            : PhaseViewModel.message(e);
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.phases.classifyProduct(
        productId: widget.product.id,
        referenceId: _selectedReferenceId,
        expectedRevision: _revision,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = PhaseViewModel.message(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      title: const Text('Clasificar tipo agrícola'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Publicación: ${widget.product.name} (${widget.product.categoryName})',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (_status != null)
                AgroPanel(
                  color: AppColors.primarySurface,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Regla efectiva actual: ${_status!.originLabel}'),
                      if (_status!.duracion != null)
                        Text(
                          'Duración configurada: ${formatDaysEs(_status!.duracion!)}',
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              AgriculturalTypeSelector(
                categoryId: widget.product.categoryId,
                selectedReferenceId: _selectedReferenceId,
                enabled: widget.enabled,
                readOnly: _saving,
                clearIncompatibleOnLoad: false,
                onChanged: (item) =>
                    setState(() => _selectedReferenceId = item?.referencia),
              ),
              const SizedBox(height: 8),
              Text(
                'Si modificas la clasificación, puede cambiar la regla heredada y la fecha estimada de revisión comercial. Tus contadores de fase, stock, pedidos y reservas se conservan.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppColors.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        if (!_loading && _error == null || _status != null)
          FilledButton(
            onPressed: _saving || _loading ? null : _save,
            child: Text(_saving ? 'Guardando...' : 'Guardar clasificación'),
          ),
      ],
    ),
  );
}
