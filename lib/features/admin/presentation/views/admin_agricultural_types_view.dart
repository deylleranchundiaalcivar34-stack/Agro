import '../../../../core/widgets/agro_feedback.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_select_field.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../products/data/models/agricultural_type.dart';
import '../../../products/data/models/phase_proposal.dart';
import '../../data/models/admin_commercial_rule.dart';
import '../viewmodels/admin_commercial_rules_viewmodel.dart';
import 'admin_commercial_rules_view.dart';

/// Vista y sección reutilizable para administrar tipos agrícolas, agrupación de referencias y sus reglas.
class AdminAgriculturalTypesView extends StatefulWidget {
  const AdminAgriculturalTypesView({
    super.key,
    this.viewModel,
    this.enabled,
    this.rulesEnabled,
    this.revision = 0,
    this.embedded = false,
  });

  final AdminCommercialRulesViewModel? viewModel;
  final bool? enabled;
  final bool? rulesEnabled;
  final int revision;
  final bool embedded;

  @override
  State<AdminAgriculturalTypesView> createState() =>
      _AdminAgriculturalTypesViewState();
}

class _AdminAgriculturalTypesViewState
    extends State<AdminAgriculturalTypesView> {
  late final AdminCommercialRulesViewModel _model;
  final _searchController = TextEditingController();
  int? _selectedCategoryId;

  bool get _enabled => widget.enabled ?? agriculturalTypesEnabled;
  bool get _rulesEnabled => widget.rulesEnabled ?? assistedPhasesEnabled;

  @override
  void initState() {
    super.initState();
    _model = widget.viewModel ?? createAdminCommercialRulesViewModel(context);
    _model.addListener(_changed);
    if (_enabled && canAccessAdminCommercialRules(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_bootstrap());
      });
    }
  }

  @override
  void didUpdateWidget(covariant AdminAgriculturalTypesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision &&
        _enabled &&
        canAccessAdminCommercialRules(context)) {
      unawaited(_bootstrap());
    }
  }

  Future<void> _bootstrap() async {
    if (_model.categories.isEmpty && !_model.loadingOverview) {
      await _model.loadCategoriesOverview();
    }
    if (!mounted) return;
    final initialCat =
        _selectedCategoryId ??
        _model.selectedTypeCategoryId ??
        _model.categories.firstOrNull?.id;
    if (initialCat != null) {
      _selectedCategoryId = initialCat;
      await _model.loadAgriculturalTypes(
        initialCat,
        loadRules: _rulesEnabled,
      );
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _searchController.dispose();
    _model.removeListener(_changed);
    if (widget.viewModel == null) _model.dispose();
    super.dispose();
  }

  Future<void> _selectCategory(int? categoryId) async {
    if (categoryId == null) return;
    setState(() => _selectedCategoryId = categoryId);
    await _model.loadAgriculturalTypes(categoryId, loadRules: _rulesEnabled);
  }

  Future<void> _makeCanonical(AgriculturalTypeItem item) async {
    final categoryId = _selectedCategoryId;
    if (categoryId == null) return;
    final err = await _model.groupReference(
      reference: item,
      categoryId: categoryId,
      typeId: item.referencia,
      enabled: true,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showAgroSnackBar(
        SnackBar(
          content: Text(
            err ??
                '"${item.nombre}" quedó definido como tipo agrícola principal.',
          ),
        ),
      );
  }

  Future<void> _toggleEnabled(AgriculturalTypeItem item) async {
    final categoryId = _selectedCategoryId;
    if (categoryId == null || item.tipo == null) return;
    final nextEnabled = !item.habilitada;
    final err = await _model.groupReference(
      reference: item,
      categoryId: categoryId,
      typeId: item.tipo!,
      enabled: nextEnabled,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showAgroSnackBar(
        SnackBar(
          content: Text(
            err ??
                (nextEnabled
                    ? 'Referencia "${item.nombre}" reactivada para nuevas publicaciones.'
                    : 'Referencia "${item.nombre}" desactivada. Las publicaciones y reglas previas se conservan.'),
          ),
        ),
      );
  }

  Future<void> _groupAsVariety(
    AgriculturalTypeItem item,
    List<AgriculturalTypeItem> canonicals,
  ) async {
    final categoryId = _selectedCategoryId;
    if (categoryId == null) return;
    final candidates = canonicals
        .where((c) => c.habilitada && c.referencia != item.referencia)
        .toList();
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showAgroSnackBar(
          const SnackBar(
            content: Text(
              'Primero define un tipo agrícola principal activo en esta categoría antes de agrupar variedades.',
            ),
          ),
        );
      return;
    }

    int selectedType = candidates.any((c) => c.referencia == item.tipo)
        ? item.tipo!
        : candidates.first.referencia;

    final confirmed = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          scrollable: true,
          title: const Text('Agrupar bajo tipo agrícola'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Referencia: ${item.displayLabel}'),
              const SizedBox(height: 12),
              AgroSelectField<int>(
                initialValue: selectedType,
                decoration: const InputDecoration(
                  labelText: 'Tipo agrícola principal',
                  border: OutlineInputBorder(),
                ),
                options: [
                  for (final canon in candidates)
                    AgroSelectOption(canon.referencia, canon.nombre),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => selectedType = value);
                  }
                },
              ),
              const SizedBox(height: 8),
              const Text(
                'Agrupar esta referencia conserva su ID histórico y permite heredar las reglas del tipo elegido.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(selectedType),
              child: const Text('Confirmar agrupación'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirmed == null) return;

    final err = await _model.groupReference(
      reference: item,
      categoryId: categoryId,
      typeId: confirmed,
      enabled: true,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showAgroSnackBar(
        SnackBar(
          content: Text(
            err ?? 'Referencia agrupada correctamente en el tipo seleccionado.',
          ),
        ),
      );
  }

  Future<void> _openTypeRules(AgriculturalTypeItem typeItem) async {
    final categoryId = _selectedCategoryId;
    final categoryName = _model.categories
        .where((c) => c.id == categoryId)
        .firstOrNull
        ?.name;
    await showAdminScopeRulesDialog(
      context,
      scope: AdminRuleScope.typeScope(
        id: typeItem.effectiveTypeId,
        label: typeItem.nombreTipo?.isNotEmpty == true
            ? typeItem.nombreTipo!
            : typeItem.nombre,
        categoryId: categoryId,
        categoryLabel: categoryName,
      ),
      viewModel: _model,
      enabled: _rulesEnabled,
      typesEnabled: _enabled,
    );
  }

  void _showAssociatedPublicationsDependency(AgriculturalTypeItem item) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Publicaciones asociadas'),
        content: Text(
          'Tipo: ${item.displayTypeLabel}\n\n'
          'El contrato remoto actual (`agro_admin_listar_productos`) aún no incluye filtro por tipo agrícola o referencia. '
          'Para evitar consultas directas inseguras desde el cliente, el listado filtrado requiere habilitar el parámetro de tipo en una RPC administrativa posterior.\n\n'
          'Mientras tanto, puedes revisar la regla efectiva individual y las publicaciones existentes desde el detalle administrativo de cada producto.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthViewModel?>();
    final roleAllowed =
        auth == null ||
        (auth.isVerifiedAdministrator &&
            auth.selectedRole == UserRole.admin &&
            !auth.isAdminProducerMode);

    if (!_enabled) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'La administración de tipos agrícolas está desactivada en esta compilación.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (!roleAllowed || _model.denied) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Acceso restringido: la administración de tipos agrícolas es exclusiva del administrador activo.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final categoryId =
        _selectedCategoryId ??
        _model.selectedTypeCategoryId ??
        _model.categories.firstOrNull?.id;
    final allItems = categoryId == null
        ? const <AgriculturalTypeItem>[]
        : _model.typesForCategory(categoryId);
    final visibleItems = categoryId == null
        ? const <AgriculturalTypeItem>[]
        : _model.visibleTypesFor(categoryId);
    final canonicals = allItems.where((e) => e.isCanonical).toList();
    final varietiesCount = allItems.where((e) => e.isVariety).length;
    final ungroupedCount = allItems.where((e) => e.isUngrouped).length;
    final disabledCount = allItems.where((e) => !e.habilitada).length;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AgroPanel(
          color: AppColors.primarySurface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tipos agrícolas sobre catálogo oficial',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              const Text(
                'Agrupa referencias aprobadas en tipos agrícolas principales y variedades sin crear catálogos paralelos ni alterar publicaciones existentes.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_model.categories.isNotEmpty)
          AgroSelectField<int>(
            initialValue: categoryId,
            decoration: const InputDecoration(
              labelText: 'Filtrar por categoría',
              prefixIcon: Icon(Icons.category_outlined),
              border: OutlineInputBorder(),
            ),
            options: [
              for (final cat in _model.categories)
                AgroSelectOption(cat.id, cat.name),
            ],
            onChanged: _model.loadingTypes || _model.saving
                ? null
                : _selectCategory,
          ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('admin-types-search'),
          controller: _searchController,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            labelText: 'Buscar tipo, referencia o alias',
            border: const OutlineInputBorder(),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Limpiar búsqueda',
                    onPressed: () {
                      _searchController.clear();
                      _model.setTypeQuery('');
                    },
                    icon: const Icon(Icons.clear),
                  ),
          ),
          onChanged: _model.setTypeQuery,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Chip(label: Text('Principales: ${canonicals.length}')),
            Chip(label: Text('Variedades: $varietiesCount')),
            Chip(label: Text('Sin agrupar: $ungroupedCount')),
            if (disabledCount > 0) Chip(label: Text('Inactivas: $disabledCount')),
          ],
        ),
        const SizedBox(height: 10),
        if (_model.unavailable)
          AgroPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _model.errorMessage ??
                      'Los tipos agrícolas todavía no están desplegados en el servidor.',
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: categoryId == null
                      ? _bootstrap
                      : () => _model.loadAgriculturalTypes(
                          categoryId,
                          loadRules: _rulesEnabled,
                        ),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
              ],
            ),
          )
        else if (_model.loadingTypes && allItems.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_model.errorMessage != null && allItems.isEmpty)
          AgroPanel(
            child: Text(
              _model.errorMessage!,
              style: const TextStyle(color: AppColors.error),
            ),
          )
        else if (visibleItems.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'No hay referencias ni tipos agrícolas para este filtro.',
            ),
          )
        else
          for (final item in visibleItems)
            _buildTypeCard(context, item: item, canonicals: canonicals),
      ],
    );

    if (widget.embedded) return content;

    return RefreshIndicator(
      onRefresh: () => categoryId == null
          ? _bootstrap()
          : _model.loadAgriculturalTypes(categoryId, loadRules: _rulesEnabled),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [content],
      ),
    );
  }

  Widget _buildTypeCard(
    BuildContext context, {
    required AgriculturalTypeItem item,
    required List<AgriculturalTypeItem> canonicals,
  }) {
    final activeTypeRule = item.isCanonical && _rulesEnabled
        ? _model.activeRuleForType(item.referencia)
        : null;
    final roleBadge = !item.habilitada
        ? 'Desactivada'
        : item.isCanonical
        ? 'Tipo agrícola principal'
        : item.isVariety
        ? 'Variedad de ${item.nombreTipo ?? 'Tipo #${item.tipo}'}'
        : 'Sin agrupar';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  item.displayLabel,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Chip(
                  label: Text(roleBadge),
                  backgroundColor: !item.habilitada
                      ? AppColors.warningSurface
                      : AppColors.primarySurface,
                ),
              ],
            ),
            if (item.alias.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Alias aprobados: ${item.alias.join(', ')}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (item.isCanonical && _rulesEnabled) ...[
              const SizedBox(height: 6),
              Text(
                activeTypeRule == null
                    ? 'Regla comercial por tipo: Sin regla vigente (hereda de categoría).'
                    : 'Regla comercial del tipo: Venta directa ${activeTypeRule.directSaleDays} d · Canales alternativos ${activeTypeRule.alternativeChannelsDays} d (desde ${formatPhaseDateEs(activeTypeRule.effectiveFrom)}).',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (item.isVariety) ...[
              const SizedBox(height: 6),
              Text(
                'Vínculo fijo bajo ${item.nombreTipo ?? 'Tipo #${item.tipo}'}; solo se admite activar o desactivar.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (item.isUngrouped) ...[
                  OutlinedButton(
                    onPressed: _model.saving ? null : () => _makeCanonical(item),
                    child: const Text('Definir como tipo principal'),
                  ),
                  OutlinedButton(
                    onPressed: _model.saving
                        ? null
                        : () => _groupAsVariety(item, canonicals),
                    child: const Text('Agrupar en tipo'),
                  ),
                ],
                if (item.tipo != null)
                  TextButton(
                    onPressed: _model.saving ? null : () => _toggleEnabled(item),
                    child: Text(item.habilitada ? 'Desactivar' : 'Reactivar'),
                  ),
                if (item.isCanonical && _rulesEnabled)
                  FilledButton.tonalIcon(
                    onPressed: () => _openTypeRules(item),
                    icon: const Icon(Icons.tune_outlined, size: 18),
                    label: Text(
                      activeTypeRule == null
                          ? 'Configurar regla'
                          : 'Reglas del tipo',
                    ),
                  ),
                TextButton.icon(
                  onPressed: () => _showAssociatedPublicationsDependency(item),
                  icon: const Icon(Icons.inventory_2_outlined, size: 18),
                  label: const Text('Publicaciones'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
