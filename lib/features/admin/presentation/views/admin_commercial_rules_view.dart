import '../../../../core/widgets/agro_feedback.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../products/data/models/phase_proposal.dart';
import '../../data/models/admin_category.dart';
import '../../data/models/admin_commercial_rule.dart';
import '../../data/models/admin_product.dart';
import '../../data/repositories/admin_categories_repository.dart';
import '../../data/repositories/admin_commercial_rules_repository.dart';
import '../../data/repositories/admin_products_repository.dart';
import '../../data/services/admin_categories_service.dart';
import '../../data/services/admin_commercial_rules_service.dart';
import '../../data/services/admin_products_service.dart';
import '../viewmodels/admin_commercial_rules_viewmodel.dart';
import 'admin_agricultural_types_view.dart';

bool canAccessAdminCommercialRules(BuildContext context) {
  final auth = context.read<AuthViewModel?>();
  if (auth == null) return true;
  return auth.isVerifiedAdministrator &&
      auth.selectedRole == UserRole.admin &&
      !auth.isAdminProducerMode;
}

AdminCommercialRulesViewModel createAdminCommercialRulesViewModel(
  BuildContext context,
) {
  final supabase = SupabaseService();
  final auth = context.read<AuthViewModel?>();
  bool canManage() =>
      auth == null ||
      (auth.isVerifiedAdministrator &&
          auth.selectedRole == UserRole.admin &&
          !auth.isAdminProducerMode);
  return AdminCommercialRulesViewModel(
    AdminCommercialRulesRepository(
      AdminCommercialRulesService(supabase, canAccessAdmin: canManage),
    ),
    categoriesRepository: AdminCategoriesRepository(
      AdminCategoriesService(supabase),
    ),
    productsRepository: AdminProductsRepository(AdminProductsService(supabase)),
    canManageAdmin: canManage,
  );
}

String _formatDateLabel(BuildContext context, DateTime date) =>
    formatPhaseDateEs(date);

const String _expirationDistinctionCopy =
    'Los periodos comerciales definen los días desde la cosecha real para sugerir cambios de fase asistidos. No representan fechas de caducidad, vida útil ni aptitud para el consumo.';

const String _expirationDistinctionCopyV2 =
    'Cada periodo comienza al ingresar efectivamente a su fase comercial. La fecha de vigencia de la regla es independiente de la fecha real de cosecha y del ingreso a fase. No representan fechas de caducidad ni garantía de seguridad alimentaria.';

const String _ruleImpactCopy =
    'Con ETAPA 2 instalada, las nuevas versiones se asignan a nuevas publicaciones según su vigencia. Los lotes publicados conservan su plazo. Una versión ya asignada requiere crear otra vigencia. Sin ETAPA 2, el servidor mantiene el comportamiento anterior: los cambios pueden afectar evaluaciones y propuestas existentes. No cambia automáticamente fases, inventario, precios ni pedidos.';

String _priorityChainLabel(bool typesEnabled) => typesEnabled
    ? '1. Publicación específica  →  2. Tipo agrícola  →  3. Categoría  →  4. Sin regla'
    : '1. Producto específico  →  2. Categoría  →  3. Sin configuración';

/// Gestión administrativa de periodos comerciales por categoría, tipo agrícola y excepciones por producto.
class AdminCommercialRulesView extends StatefulWidget {
  const AdminCommercialRulesView({
    super.key,
    this.viewModel,
    this.enabled,
    this.typesEnabled,
    this.revision = 0,
  });

  final AdminCommercialRulesViewModel? viewModel;
  final bool? enabled;
  final bool? typesEnabled;
  final int revision;

  @override
  State<AdminCommercialRulesView> createState() =>
      _AdminCommercialRulesViewState();
}

class _AdminCommercialRulesViewState extends State<AdminCommercialRulesView> {
  late final AdminCommercialRulesViewModel _model;
  final _categorySearch = TextEditingController();
  final _productSearch = TextEditingController();
  Timer? _debounce;
  int _section = 0; // 0 = Categorías, 1 = Productos, 2 = Tipos agrícolas

  bool get _enabled => widget.enabled ?? assistedPhasesEnabled;
  bool get _typesEnabled => widget.typesEnabled ?? agriculturalTypesEnabled;

  @override
  void initState() {
    super.initState();
    _model = widget.viewModel ?? createAdminCommercialRulesViewModel(context);
    _model.addListener(_changed);
    if (_enabled && canAccessAdminCommercialRules(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_model.loadCategoriesOverview());
      });
    }
  }

  @override
  void didUpdateWidget(covariant AdminCommercialRulesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision &&
        _enabled &&
        canAccessAdminCommercialRules(context)) {
      unawaited(_model.loadCategoriesOverview());
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _categorySearch.dispose();
    _productSearch.dispose();
    _model.removeListener(_changed);
    if (widget.viewModel == null) _model.dispose();
    super.dispose();
  }

  Future<void> _openCategoryRules(AdminCategory category) async {
    await showAdminScopeRulesDialog(
      context,
      scope: AdminRuleScope.category(id: category.id, label: category.name),
      viewModel: _model,
      enabled: _enabled,
      typesEnabled: _typesEnabled,
    );
  }

  Future<void> _openProductRules(AdminProduct product) async {
    final categoryId =
        product.categoryId ?? _model.resolveCategoryIdByName(product.category);
    await showAdminScopeRulesDialog(
      context,
      scope: AdminRuleScope.product(
        id: product.id,
        label: product.name,
        categoryId: categoryId,
        categoryLabel: product.category,
      ),
      viewModel: _model,
      enabled: _enabled,
      typesEnabled: _typesEnabled,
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
            'La configuración de reglas comerciales está desactivada en esta compilación.',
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
            'Acceso restringido: la administración de reglas comerciales no está disponible en modo productor ni para cuentas sin rol administrativo.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => switch (_section) {
        0 => _model.loadCategoriesOverview(),
        1 => _model.searchProducts(_productSearch.text),
        _ => _model.loadCategoriesOverview(),
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _RulesGuidancePanel(typesEnabled: _typesEnabled),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Por categoría'),
                selected: _section == 0,
                onSelected: (_) => setState(() => _section = 0),
              ),
              if (_typesEnabled)
                ChoiceChip(
                  label: const Text('Por tipo agrícola'),
                  selected: _section == 2,
                  onSelected: (_) => setState(() => _section = 2),
                ),
              ChoiceChip(
                label: const Text('Excepciones por producto'),
                selected: _section == 1,
                onSelected: (_) {
                  setState(() => _section = 1);
                  if (_model.searchedProducts.isEmpty &&
                      !_model.loadingProducts) {
                    unawaited(_model.searchProducts(_productSearch.text));
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_model.unavailable)
            AgroPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _model.errorMessage ??
                        'Las reglas comerciales todavía no están disponibles en el servidor.',
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _model.loadCategoriesOverview,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reintentar'),
                  ),
                ],
              ),
            )
          else if (_section == 0)
            ..._buildCategoriesSection(context)
          else if (_section == 2 && _typesEnabled)
            AdminAgriculturalTypesView(
              viewModel: _model,
              enabled: _typesEnabled,
              rulesEnabled: _enabled,
              embedded: true,
            )
          else
            ..._buildProductsSection(context),
        ],
      ),
    );
  }

  List<Widget> _buildCategoriesSection(BuildContext context) {
    final visible = _model.visibleCategories;
    final configured = _model.categories.length - _model.unconfiguredCategoriesCount;
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _StatusPill('Categorías: ${_model.categories.length}'),
          _StatusPill('Con regla: $configured'),
          _StatusPill(
            'Sin configuración: ${_model.unconfiguredCategoriesCount}',
            warning: _model.unconfiguredCategoriesCount > 0,
          ),
        ],
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilterChip(
            label: const Text('Todas'),
            selected: _model.filter == AdminCategoryRuleFilter.all,
            onSelected: (_) => _model.setFilter(AdminCategoryRuleFilter.all),
          ),
          FilterChip(
            label: const Text('Sin configuración'),
            selected: _model.filter == AdminCategoryRuleFilter.unconfigured,
            onSelected: (_) =>
                _model.setFilter(AdminCategoryRuleFilter.unconfigured),
          ),
          FilterChip(
            label: const Text('Configuradas'),
            selected: _model.filter == AdminCategoryRuleFilter.configured,
            onSelected: (_) =>
                _model.setFilter(AdminCategoryRuleFilter.configured),
          ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _categorySearch,
        maxLength: 100,
        decoration: const InputDecoration(
          labelText: 'Filtrar categorías',
          prefixIcon: Icon(Icons.search),
          border: OutlineInputBorder(),
          counterText: '',
        ),
        onChanged: _model.setCategoryQuery,
      ),
      const SizedBox(height: 12),
      if (_model.loadingOverview)
        const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: CircularProgressIndicator(),
          ),
        )
      else if (_model.errorMessage != null)
        Column(
          children: [
            Text(_model.errorMessage!),
            TextButton.icon(
              onPressed: _model.loadCategoriesOverview,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        )
      else if (visible.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('No hay categorías que coincidan con este filtro.'),
        )
      else
        for (final category in visible) _CategoryRuleCard(
          category: category,
          activeRule: _model.activeRuleForCategory(category.id),
          futureCount: _model.futureRulesForCategory(category.id).length,
          onManage: () => _openCategoryRules(category),
        ),
    ];
  }

  List<Widget> _buildProductsSection(BuildContext context) => [
    Row(
      children: [
        Expanded(
          child: TextField(
            controller: _productSearch,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: 'Buscar producto para ver regla efectiva o excepciones',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
              counterText: '',
            ),
            onChanged: (value) {
              _debounce?.cancel();
              _debounce = Timer(
                const Duration(milliseconds: 350),
                () => _model.searchProducts(value),
              );
            },
          ),
        ),
        IconButton(
          tooltip: 'Buscar productos',
          onPressed: () => _model.searchProducts(_productSearch.text),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    const SizedBox(height: 12),
    if (_model.loadingProducts)
      const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      )
    else if (_model.searchedProducts.isEmpty)
      const Padding(
        padding: EdgeInsets.all(16),
        child: Text('No se encontraron productos para revisar.'),
      )
    else
      for (final product in _model.searchedProducts)
        Card(
          child: ListTile(
            title: Text(product.name),
            subtitle: Text(
              'Categoría: ${product.category.isEmpty ? 'Sin categoría' : product.category} · Fase: ${product.phase}',
            ),
            trailing: TextButton(
              onPressed: () => _openProductRules(product),
              child: const Text('Regla efectiva'),
            ),
            onTap: () => _openProductRules(product),
          ),
        ),
  ];
}

class _RulesGuidancePanel extends StatelessWidget {
  const _RulesGuidancePanel({this.typesEnabled = false});
  final bool typesEnabled;

  @override
  Widget build(BuildContext context) => AgroPanel(
    color: AppColors.primarySurface,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Prioridad de configuración',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(_priorityChainLabel(typesEnabled)),
        const SizedBox(height: 8),
        Text(
          typesEnabled
              ? _expirationDistinctionCopyV2
              : _expirationDistinctionCopy,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 6),
        Text(
          _ruleImpactCopy,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    ),
  );
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.label, {this.warning = false});
  final String label;
  final bool warning;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: warning ? AppColors.warningSurface : AppColors.primarySurface,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        color: warning ? AppColors.warningText : AppColors.primaryDark,
      ),
    ),
  );
}

class _CategoryRuleCard extends StatelessWidget {
  const _CategoryRuleCard({
    required this.category,
    required this.activeRule,
    required this.futureCount,
    required this.onManage,
  });

  final AdminCategory category;
  final AdminCommercialRule? activeRule;
  final int futureCount;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  category.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                _StatusPill(
                  activeRule != null
                      ? 'Configurada'
                      : futureCount > 0
                      ? 'Programada futura'
                      : 'Sin configuración',
                  warning: activeRule == null && futureCount == 0,
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (activeRule != null)
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('Venta directa: ${formatDaysEs(activeRule!.directSaleDays)}'),
                Text(
                  'Canales alternativos: ${formatDaysEs(activeRule!.alternativeChannelsDays)}',
                ),
                Text(
                  'Desde: ${_formatDateLabel(context, activeRule!.effectiveFrom)}',
                ),
              ],
            )
          else
            const Text(
              'Sin regla vigente. Los lotes sin excepción por producto quedarán sin plazos configurados.',
            ),
          if (futureCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Versiones programadas a futuro: $futureCount',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: onManage,
              icon: const Icon(Icons.tune_outlined, size: 18),
              label: Text(
                activeRule == null && futureCount == 0
                    ? 'Configurar regla'
                    : 'Administrar calendario',
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Sección de detalle de producto administrativo para inspeccionar prioridad y excepciones.
class AdminProductRulesSection extends StatefulWidget {
  const AdminProductRulesSection({
    super.key,
    required this.product,
    this.categoryId,
    this.viewModel,
    this.enabled,
    this.typesEnabled,
  });

  final AdminProduct product;
  final int? categoryId;
  final AdminCommercialRulesViewModel? viewModel;
  final bool? enabled;
  final bool? typesEnabled;

  @override
  State<AdminProductRulesSection> createState() =>
      _AdminProductRulesSectionState();
}

class _AdminProductRulesSectionState extends State<AdminProductRulesSection> {
  late final AdminCommercialRulesViewModel _model;
  int? _resolvedCategoryId;

  bool get _enabled => widget.enabled ?? assistedPhasesEnabled;
  bool get _typesEnabled => widget.typesEnabled ?? agriculturalTypesEnabled;

  @override
  void initState() {
    super.initState();
    _resolvedCategoryId = widget.categoryId ?? widget.product.categoryId;
    _model = widget.viewModel ?? createAdminCommercialRulesViewModel(context);
    _model.addListener(_changed);
    if (_enabled && canAccessAdminCommercialRules(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load());
      });
    }
  }

  Future<void> _load() async {
    await _model.loadProductRules(
      productId: widget.product.id,
      categoryId: _resolvedCategoryId,
      inspectPeriodStatus: _typesEnabled,
    );
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _model.removeListener(_changed);
    if (widget.viewModel == null) _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    final auth = context.watch<AuthViewModel?>();
    final roleAllowed =
        auth == null ||
        (auth.isVerifiedAdministrator &&
            auth.selectedRole == UserRole.admin &&
            !auth.isAdminProducerMode);
    if (!roleAllowed) return const SizedBox.shrink();

    final periodStatus = _typesEnabled
        ? _model.periodStatusForProduct(widget.product.id)
        : null;
    final effective = _model.effectiveForProduct(
      widget.product.id,
      categoryId: _resolvedCategoryId,
      agriculturalTypeId: periodStatus?.tipo,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.rule_outlined, color: AppColors.primaryDark),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Regla comercial efectiva',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Actualizar reglas del producto',
                  onPressed: _model.loadingScope ? null : _load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Prioridad: ${_priorityChainLabel(_typesEnabled)}'),
            const SizedBox(height: 8),
            if (_model.loadingScope)
              const LinearProgressIndicator()
            else if (_model.unavailable || _model.denied)
              Text(
                _model.errorMessage ??
                    'Reglas comerciales no disponibles actualmente.',
              )
            else if (_model.errorMessage != null)
              Text(
                _model.errorMessage!,
                style: const TextStyle(color: AppColors.error),
              )
            else ...[
              _StatusPill(
                'Origen efectivo: ${effective.source.labelFor(typesEnabled: _typesEnabled)}',
                warning: effective.source == AdminEffectiveSource.none,
              ),
              if (periodStatus != null) ...[
                const SizedBox(height: 6),
                Text(
                  periodStatus.referencia != null
                      ? 'Clasificación: referencia #${periodStatus.referencia}'
                            '${periodStatus.tipo != null ? ' (tipo #${periodStatus.tipo})' : ''}'
                      : 'Clasificación: Sin tipo agrícola asignado',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 8),
              if (effective.effectiveRule case final active?) ...[
                Text('Venta directa: ${formatDaysEs(active.directSaleDays)}'),
                Text(
                  'Canales alternativos: ${formatDaysEs(active.alternativeChannelsDays)}',
                ),
                if (!_typesEnabled)
                  Text(
                    'Umbral acumulado a revisión orgánica: ${formatDaysEs(active.organicReviewDays)} desde cosecha real',
                  )
                else
                  Text(
                    'Duración independiente al ingresar a cada fase (Venta directa ${active.directSaleDays} d · Canales alternativos ${active.alternativeChannelsDays} d).',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                Text(
                  'Vigente desde: ${_formatDateLabel(context, active.effectiveFrom)}',
                ),
              ] else
                const Text(
                  'Sin configuración: no hay excepción vigente en la publicación ni regla vigente heredable.',
                ),
              if (effective.futureProductRules.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Excepciones programadas a futuro: ${effective.futureProductRules.length}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                _typesEnabled
                    ? _expirationDistinctionCopyV2
                    : _expirationDistinctionCopy,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => showAdminScopeRulesDialog(
                  context,
                  scope: AdminRuleScope.product(
                    id: widget.product.id,
                    label: widget.product.name,
                    categoryId: _resolvedCategoryId,
                    agriculturalTypeId: periodStatus?.tipo,
                    categoryLabel: widget.product.category,
                  ),
                  viewModel: _model,
                  enabled: _enabled,
                  typesEnabled: _typesEnabled,
                ),
                icon: const Icon(Icons.edit_calendar_outlined),
                label: const Text('Gestionar excepciones del producto'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Diálogo completo para consultar calendario, crear, sustituir y retirar versiones.
Future<void> showAdminScopeRulesDialog(
  BuildContext context, {
  required AdminRuleScope scope,
  required AdminCommercialRulesViewModel viewModel,
  bool? enabled,
  bool? typesEnabled,
}) => showDialog<void>(
  context: context,
  builder: (_) => _AdminScopeRulesDialog(
    scope: scope,
    viewModel: viewModel,
    enabled: enabled ?? assistedPhasesEnabled,
    typesEnabled: typesEnabled ?? agriculturalTypesEnabled,
  ),
);

class _AdminScopeRulesDialog extends StatefulWidget {
  const _AdminScopeRulesDialog({
    required this.scope,
    required this.viewModel,
    required this.enabled,
    required this.typesEnabled,
  });

  final AdminRuleScope scope;
  final AdminCommercialRulesViewModel viewModel;
  final bool enabled;
  final bool typesEnabled;

  @override
  State<_AdminScopeRulesDialog> createState() => _AdminScopeRulesDialogState();
}

class _AdminScopeRulesDialogState extends State<_AdminScopeRulesDialog> {
  String? _feedback;
  AgroFeedbackKind _feedbackKind = AgroFeedbackKind.success;
  void _showFeedback(String message, {AgroFeedbackKind kind = AgroFeedbackKind.success}) {
    setState(() {
      _feedback = message;
      _feedbackKind = kind;
    });
  }
  @override
  void initState() {
    super.initState();
    widget.viewModel.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshScope());
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.viewModel.removeListener(_changed);
    super.dispose();
  }

  Future<void> _refreshScope() {
    return switch (widget.scope.type) {
      AdminRuleScopeType.product => widget.viewModel.loadProductRules(
        productId: widget.scope.productId!,
        categoryId: widget.scope.categoryId,
        agriculturalTypeId: widget.scope.agriculturalTypeId,
        inspectPeriodStatus: widget.typesEnabled,
      ),
      AdminRuleScopeType.type => widget.viewModel.loadTypeRules(
        widget.scope.agriculturalTypeId!,
      ),
      AdminRuleScopeType.category => widget.viewModel.loadCategoryRules(
        widget.scope.categoryId!,
      ),
    };
  }

  Future<void> _openEditor({AdminCommercialRule? existing}) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RulePeriodFormDialog(
        scope: widget.scope,
        viewModel: widget.viewModel,
        existing: existing,
        typesEnabled: widget.typesEnabled,
      ),
    );
    if (!mounted || saved != true) return;
    _showFeedback(existing == null
        ? 'Regla comercial registrada y auditada.'
        : 'Versión de regla reemplazada correctamente.');
  }

  Future<void> _withdraw(AdminCommercialRule rule) async {
    final scopeType = widget.scope.type;
    final inheritanceCopy = switch (scopeType) {
      AdminRuleScopeType.product =>
        'Regirá automáticamente una versión anterior del producto, o la regla de tipo o categoría si existe.',
      AdminRuleScopeType.type =>
        'Regirá automáticamente una versión anterior del tipo o la regla de categoría si existe.',
      AdminRuleScopeType.category =>
        'Regirá automáticamente una versión anterior de la categoría; de lo contrario quedará sin configuración.',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        title: const Text('Retirar versión de regla'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _RuleSummaryBox(
              rows: [
                ('Ámbito', widget.scope.label),
                ('Vigente desde', formatPhaseDateEs(rule.effectiveFrom)),
                (
                  'Periodos',
                  'Venta directa ${rule.directSaleDays} d · Canales alternativos ${rule.alternativeChannelsDays} d',
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '• Vigencia: $inheritanceCopy',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              '• Impacto: invalida propuestas pendientes afectadas; no altera fases, inventario, precios ni pedidos.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Confirmar retiro'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final failure = await widget.viewModel.withdrawPeriod(
      rule: rule,
      productId: scopeType == AdminRuleScopeType.product
          ? widget.scope.productId
          : null,
      typeId: scopeType == AdminRuleScopeType.type
          ? widget.scope.agriculturalTypeId
          : null,
      categoryId: scopeType == AdminRuleScopeType.category
          ? widget.scope.categoryId
          : null,
      refreshCategoryId: scopeType == AdminRuleScopeType.product
          ? widget.scope.categoryId
          : null,
      refreshTypeId: scopeType == AdminRuleScopeType.product
          ? widget.scope.agriculturalTypeId
          : null,
    );
    if (!mounted) return;
    if (failure != null) {
      _showFeedback(failure, kind: AgroFeedbackKind.error);
      return;
    }
    _showFeedback('Versión retirada.');
  }

  @override
  Widget build(BuildContext context) {
    final scopeType = widget.scope.type;
    final isProduct = scopeType == AdminRuleScopeType.product;
    final model = widget.viewModel;
    final today = phaseToday();
    final scopeRules = switch (scopeType) {
      AdminRuleScopeType.product => model.calendarForProduct(
        widget.scope.productId!,
      ),
      AdminRuleScopeType.type => model.calendarForType(
        widget.scope.agriculturalTypeId!,
      ),
      AdminRuleScopeType.category => model.calendarForCategory(
        widget.scope.categoryId!,
      ),
    };
    final effective = isProduct
        ? model.effectiveForProduct(
            widget.scope.productId!,
            categoryId: widget.scope.categoryId,
            agriculturalTypeId:
                widget.scope.agriculturalTypeId ??
                model.periodStatusForProduct(widget.scope.productId!)?.tipo,
            today: today,
          )
        : null;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 600,
          maxHeight: MediaQuery.sizeOf(context).height * .88,
        ),
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: 60,
            backgroundColor: AppColors.surface,
            foregroundColor: AppColors.textPrimary,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: const CloseButton(),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.scope.scopeTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                Text(
                  widget.scope.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Actualizar calendario',
                onPressed: model.loadingScope ? null : _refreshScope,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              if (_feedback case final message?) ...[
                AgroAlert(message, kind: _feedbackKind),
                const SizedBox(height: 12),
              ],
              if (!widget.enabled || !model.isAdminAuthorized)
                const Text('Operación no disponible.')
              else if (model.loadingScope && scopeRules.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (model.unavailable || model.denied)
                Text(model.errorMessage ?? 'Reglas no disponibles.')
              else ...[
                if (effective != null) ...[
                  AgroPanel(
                    color: AppColors.primarySurface,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Prioridad y regla efectiva hoy',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(_priorityChainLabel(widget.typesEnabled)),
                        const SizedBox(height: 6),
                        _StatusPill(
                          'Aplica: ${effective.source.labelFor(typesEnabled: widget.typesEnabled)}',
                          warning:
                              effective.source == AdminEffectiveSource.none,
                        ),
                        const SizedBox(height: 6),
                        if (effective.effectiveRule case final active?)
                          Text(
                            widget.typesEnabled
                                ? 'Venta directa: ${active.directSaleDays} d · Canales alternativos: ${active.alternativeChannelsDays} d (contados desde entrada a fase) desde ${_formatDateLabel(context, active.effectiveFrom)}'
                                : 'Venta directa: ${active.directSaleDays} d · Canales alternativos: ${active.alternativeChannelsDays} d (total orgánico: ${active.organicReviewDays} d) desde ${_formatDateLabel(context, active.effectiveFrom)}',
                          )
                        else
                          const Text(
                            'Este producto no tiene ninguna regla vigente aplicable.',
                          ),
                        if (widget.scope.categoryId == null &&
                            widget.scope.categoryLabel != null &&
                            widget.scope.categoryLabel!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Categoría: ${widget.scope.categoryLabel}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        if (effective.typeRule != null &&
                            effective.source == AdminEffectiveSource.product)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Regla de tipo agrícola heredable si se retira la excepción: ${effective.typeRule!.directSaleDays} d / ${effective.typeRule!.alternativeChannelsDays} d.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          )
                        else if (effective.categoryRule != null &&
                            (effective.source == AdminEffectiveSource.product ||
                                effective.source == AdminEffectiveSource.type))
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Regla de categoría heredable si se retira la excepción: ${effective.categoryRule!.directSaleDays} d / ${effective.categoryRule!.alternativeChannelsDays} d.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                AgroPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.typesEnabled
                            ? _expirationDistinctionCopyV2
                            : _expirationDistinctionCopy,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _ruleImpactCopy,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (model.errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      model.errorMessage!,
                      style: const TextStyle(color: AppColors.error),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: model.saving ? null : () => _openEditor(),
                    icon: const Icon(Icons.add),
                    label: Text(
                      isProduct
                          ? 'Nueva excepción de producto'
                          : 'Nueva versión de periodos',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  switch (scopeType) {
                    AdminRuleScopeType.product =>
                      'Calendario de excepciones de la publicación',
                    AdminRuleScopeType.type =>
                      'Calendario de periodos del tipo agrícola',
                    AdminRuleScopeType.category =>
                      'Calendario de versiones de la categoría',
                  },
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (scopeRules.isEmpty)
                  Text(switch (scopeType) {
                    AdminRuleScopeType.product =>
                      'Sin excepciones propias registradas para este producto.',
                    AdminRuleScopeType.type =>
                      'Sin reglas propias registradas para este tipo agrícola (hereda de categoría si existe).',
                    AdminRuleScopeType.category =>
                      'Sin configuración para esta categoría.',
                  })
                else
                  for (final rule in scopeRules)
                    _buildRuleTimelineCard(
                      context,
                      rule: rule,
                      scopeRules: scopeRules,
                      today: today,
                      saving: model.saving,
                    ),
              ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRuleTimelineCard(
    BuildContext context, {
    required AdminCommercialRule rule,
    required List<AdminCommercialRule> scopeRules,
    required DateTime today,
    required bool saving,
  }) {
    final active = AdminEffectiveRule.activeInList(scopeRules, today: today);
    final status = rule.effectiveFrom.isAfter(today)
        ? AdminRuleTimelineState.future
        : active?.id == rule.id
        ? AdminRuleTimelineState.active
        : AdminRuleTimelineState.superseded;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.event_outlined,
                        size: 16,
                        color: AppColors.primaryDark,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Vigente desde ${formatPhaseDateEs(rule.effectiveFrom)}',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  _StatusPill(
                    status.label,
                    warning: status == AdminRuleTimelineState.superseded,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('Venta directa: ${formatDaysEs(rule.directSaleDays)}'),
                Text(
                  'Canales alternativos: ${formatDaysEs(rule.alternativeChannelsDays)}',
                ),
              ],
            ),
            if (!widget.typesEnabled) ...[
              const SizedBox(height: 4),
              Text(
                'Acumulado revisión orgánica: ${formatDaysEs(rule.organicReviewDays)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  onPressed: saving ? null : () => _openEditor(existing: rule),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Editar'),
                ),
                TextButton.icon(
                  onPressed: saving ? null : () => _withdraw(rule),
                  style: TextButton.styleFrom(foregroundColor: AppColors.error),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Retirar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Formulario sin valores agrícolas predeterminados; exige confirmación antes de guardar.
class _RulePeriodFormDialog extends StatefulWidget {
  const _RulePeriodFormDialog({
    required this.scope,
    required this.viewModel,
    this.existing,
    this.typesEnabled = false,
  });

  final AdminRuleScope scope;
  final AdminCommercialRulesViewModel viewModel;
  final AdminCommercialRule? existing;
  final bool typesEnabled;

  @override
  State<_RulePeriodFormDialog> createState() => _RulePeriodFormDialogState();
}

class _RulePeriodFormDialogState extends State<_RulePeriodFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late DateTime? _effectiveFrom = widget.existing?.effectiveFrom ?? phaseToday();
  late final _directController = TextEditingController(
    text: widget.existing?.directSaleDays.toString() ?? '15',
  );
  late final _altController = TextEditingController(
    text: widget.existing?.alternativeChannelsDays.toString() ?? '7',
  );
  String? _error;

  @override
  void dispose() {
    _directController.dispose();
    _altController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    if (widget.existing != null || widget.viewModel.saving) return;
    final today = phaseToday();
    final initial = _effectiveFrom ?? today;
    final chosen = await showDatePicker(
      context: context,
      initialDate: initial,
      currentDate: today,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100, 12, 31),
      helpText: 'Fecha de vigencia de la regla',
      builder: (ctx, child) => Localizations.override(
        context: ctx,
        locale: const Locale('es', 'EC'),
        delegates: GlobalMaterialLocalizations.delegates,
        child: child!,
      ),
    );
    if (chosen != null && mounted) {
      setState(() {
        _effectiveFrom = DateTime(chosen.year, chosen.month, chosen.day);
        _error = null;
      });
    }
  }

  Future<void> _submit() async {
    if (widget.viewModel.saving) return;
    final formValid = _formKey.currentState?.validate() ?? false;
    final crossError = AdminCommercialRulesViewModel.validatePeriodInputs(
      effectiveFrom: _effectiveFrom,
      directRaw: _directController.text,
      alternativeRaw: _altController.text,
    );
    if (!formValid || crossError != null) {
      setState(() => _error = crossError);
      return;
    }
    final direct = int.parse(_directController.text.trim());
    final alt = int.parse(_altController.text.trim());
    final editing = widget.existing != null;
    final vigenciaNote = widget.typesEnabled
        ? 'aplica desde la fecha indicada; cada periodo inicia al entrar a su fase.'
        : 'aplica desde la fecha indicada considerando días desde la cosecha real.';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        title: const Text('Confirmar regla comercial'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _RuleSummaryBox(
              rows: [
                (
                  'Operación',
                  editing ? 'Reemplazar versión' : 'Crear versión',
                ),
                ('Ámbito', widget.scope.label),
                ('Vigente desde', formatPhaseDateEs(_effectiveFrom!)),
                ('Venta directa', formatDaysEs(direct)),
                ('Canales alternativos', formatDaysEs(alt)),
                if (!widget.typesEnabled)
                  ('Umbral orgánico', formatDaysEs(direct + alt)),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '• Vigencia: $vigenciaNote',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              '• Seguridad alimentaria: plazos orientativos; no indican caducidad ni aptitud para el consumo.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              '• Propuestas e impacto: invalida propuestas pendientes afectadas; no cambia automáticamente fases, stock, precios ni pedidos.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirmar y guardar'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    setState(() => _error = null);
    final scopeType = widget.scope.type;
    final failure = await widget.viewModel.savePeriod(
      effectiveFrom: _effectiveFrom!,
      directSaleDays: direct,
      alternativeChannelsDays: alt,
      productId: scopeType == AdminRuleScopeType.product
          ? widget.scope.productId
          : null,
      typeId: scopeType == AdminRuleScopeType.type
          ? widget.scope.agriculturalTypeId
          : null,
      categoryId: scopeType == AdminRuleScopeType.category
          ? widget.scope.categoryId
          : null,
      refreshCategoryId: scopeType == AdminRuleScopeType.product
          ? widget.scope.categoryId
          : null,
      refreshTypeId: scopeType == AdminRuleScopeType.product
          ? widget.scope.agriculturalTypeId
          : null,
      expectedRuleId: widget.existing?.id,
    );
    if (!mounted) return;
    if (failure != null) {
      setState(() => _error = failure);
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final saving = widget.viewModel.saving;
    final editing = widget.existing != null;
    final distinction = widget.typesEnabled
        ? 'Cada periodo inicia al entrar a su fase. La vigencia es independiente y estos plazos no indican caducidad.'
        : _expirationDistinctionCopy;
    final availableHeight =
        (MediaQuery.sizeOf(context).height -
                MediaQuery.viewInsetsOf(context).bottom -
                MediaQuery.paddingOf(context).vertical -
                32)
            .clamp(120.0, 680.0);

    return PopScope(
      canPop: !saving,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 440,
            maxHeight: availableHeight,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          editing
                              ? 'Editar versión de regla'
                              : 'Configurar periodo comercial',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.scope.scopeTitle}: ${widget.scope.label}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          key: const ValueKey('rule-date-picker-button'),
                          onPressed: editing || saving ? null : _pickDate,
                          icon: const Icon(
                            Icons.calendar_today_outlined,
                            size: 18,
                          ),
                          label: Text(
                            _effectiveFrom == null
                                ? 'Seleccionar fecha de vigencia'
                                : 'Vigente desde: ${formatPhaseDateEs(_effectiveFrom!)}',
                          ),
                        ),
                        if (editing)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'La sustitución de una versión conserva la fecha vigente original.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const ValueKey('rule-direct-days'),
                          controller: _directController,
                          enabled: !saving,
                          scrollPadding: const EdgeInsets.only(bottom: 96),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Días en Venta directa',
                            hintText: 'Ingresa días enteros (>= 0)',
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) =>
                              AdminCommercialRulesViewModel.validateDaysInput(
                                value,
                                label: 'Venta directa',
                              ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const ValueKey('rule-alternative-days'),
                          controller: _altController,
                          enabled: !saving,
                          scrollPadding: const EdgeInsets.only(bottom: 96),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Días en Canales alternativos',
                            hintText: 'Ingresa días enteros (>= 0)',
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) =>
                              AdminCommercialRulesViewModel.validateDaysInput(
                                value,
                                label: 'Canales alternativos',
                              ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          distinction,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppColors.textSecondary),
                        ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(
                              _error!,
                              style: const TextStyle(color: AppColors.error),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: saving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      child: const Text('Cancelar'),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FilledButton(
                        onPressed: saving ? null : _submit,
                        child: Text(saving ? 'Guardando...' : 'Guardar regla'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RuleSummaryBox extends StatelessWidget {
  const _RuleSummaryBox({required this.rows});

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: AppColors.primarySurface,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text.rich(
              TextSpan(
                style: Theme.of(context).textTheme.bodySmall,
                children: [
                  TextSpan(
                    text: '$label: ',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: value),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
