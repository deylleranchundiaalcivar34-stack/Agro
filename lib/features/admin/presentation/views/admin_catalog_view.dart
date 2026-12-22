import '../../../../core/widgets/agro_feedback.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/network/supabase_service.dart';
import '../../../../core/widgets/agro_select_field.dart';
import '../../../products/data/models/phase_proposal.dart';
import '../../data/models/admin_catalog_reference.dart';
import '../../data/services/admin_catalog_service.dart';
import '../viewmodels/admin_catalog_viewmodel.dart';
import '../viewmodels/admin_categories_viewmodel.dart';
import '../viewmodels/admin_commercial_rules_viewmodel.dart';
import 'admin_agricultural_types_view.dart';
import 'admin_categories_view.dart';
import 'admin_commercial_rules_view.dart';
import 'admin_reference_editor.dart';

class AdminCatalogView extends StatefulWidget {
  const AdminCatalogView({
    super.key,
    this.categoriesViewModel,
    this.catalogService,
    this.rulesViewModel,
    this.rulesEnabled,
    this.typesEnabled,
  });

  final AdminCategoriesViewModel? categoriesViewModel;
  final AdminCatalogService? catalogService;
  final AdminCommercialRulesViewModel? rulesViewModel;
  final bool? rulesEnabled;
  final bool? typesEnabled;

  @override
  State<AdminCatalogView> createState() => _AdminCatalogViewState();
}

class _AdminCatalogViewState extends State<AdminCatalogView> {
  int _selected = 0;
  int _categoriesRevision = 0;
  int _referencesRevision = 0;
  int _typesRevision = 0;
  int _rulesRevision = 0;

  @override
  Widget build(BuildContext context) {
    final allowedAdmin = canAccessAdminCommercialRules(context);
    final showRules =
        (widget.rulesEnabled ?? assistedPhasesEnabled) && allowedAdmin;
    final showTypes =
        (widget.typesEnabled ?? agriculturalTypesEnabled) && allowedAdmin;
    final tabs = [
      const Tab(text: 'Categorías'),
      const Tab(text: 'Referencias'),
      if (showTypes) const Tab(text: 'Tipos agrícolas'),
      if (showRules) const Tab(text: 'Reglas'),
    ];
    final safeIndex = _selected >= tabs.length ? 0 : _selected;
    return DefaultTabController(
      length: tabs.length,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            TabBar(
              isScrollable: tabs.length > 2,
              tabAlignment: tabs.length > 2
                  ? TabAlignment.start
                  : TabAlignment.fill,
              tabs: tabs,
              onTap: (index) {
                if (_selected == index) return;
                setState(() {
                  _selected = index;
                  if (index == 1) {
                    _referencesRevision++;
                  } else if (showTypes && index == 2) {
                    _typesRevision++;
                  } else if (showRules &&
                      index == (showTypes ? 3 : 2)) {
                    _rulesRevision++;
                  }
                });
              },
            ),
            Expanded(
              child: IndexedStack(
                index: safeIndex,
                children: [
                  AdminCategoriesView(
                    viewModel: widget.categoriesViewModel,
                    catalogRevision: _categoriesRevision,
                    rulesViewModel: widget.rulesViewModel,
                    rulesEnabled: showRules,
                  ),
                  if (_referencesRevision > 0)
                    _ReferenceList(
                      revision: _referencesRevision,
                      service: widget.catalogService,
                      onSaved: () => setState(() => _categoriesRevision++),
                    )
                  else
                    const SizedBox.shrink(),
                  if (showTypes)
                    _typesRevision > 0
                        ? AdminAgriculturalTypesView(
                            viewModel: widget.rulesViewModel,
                            enabled: showTypes,
                            rulesEnabled: showRules,
                            revision: _typesRevision,
                          )
                        : const SizedBox.shrink(),
                  if (showRules)
                    _rulesRevision > 0
                        ? AdminCommercialRulesView(
                            viewModel: widget.rulesViewModel,
                            enabled: showRules,
                            typesEnabled: showTypes,
                            revision: _rulesRevision,
                          )
                        : const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReferenceList extends StatefulWidget {
  const _ReferenceList({
    required this.revision,
    required this.service,
    required this.onSaved,
  });

  final int revision;
  final AdminCatalogService? service;
  final VoidCallback onSaved;

  @override
  State<_ReferenceList> createState() => _ReferenceListState();
}

class _ReferenceListState extends State<_ReferenceList> {
  late final AdminCatalogViewModel _model;
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _model = AdminCatalogViewModel(
      widget.service ?? AdminCatalogService(SupabaseService()),
    );
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant _ReferenceList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _load({bool firstPage = false}) {
    _debounce?.cancel();
    final query = _search.text.trim();
    final resetPage = firstPage || query != _model.query;
    _model.query = query;
    return _model.load(firstPage: resetPage);
  }

  Future<void> _changePage(int offset) async {
    _model.offset = offset;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    await _load();
  }

  Future<void> _openEditor(
    Map<int, String> categories, [
    AdminCatalogReference? reference,
  ]) async {
    if (_debounce?.isActive ?? false) unawaited(_load());
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AdminReferenceEditor(
        reference: reference,
        categories: categories,
        onSave: _model.save,
      ),
    );
    if (!mounted || saved != true) return;
    widget.onSaved();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showAgroSnackBar(
        SnackBar(
          content: Text(
            reference == null
                ? 'Referencia registrada.'
                : 'Referencia actualizada.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) {
      final page = _model.page;
      final hasCategories = page != null && page.categories.isNotEmpty;
      return RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (hasCategories && _model.error == null)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: _model.saving || _model.loading
                      ? null
                      : () => _openEditor(page.categories),
                  icon: const Icon(Icons.add),
                  label: const Text('Nueva referencia'),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    maxLength: 120,
                    decoration: const InputDecoration(
                      labelText: 'Buscar nombre o sinónimo',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                    onChanged: (_) {
                      _debounce?.cancel();
                      _debounce = Timer(
                        const Duration(milliseconds: 400),
                        () => _load(),
                      );
                    },
                  ),
                ),
                IconButton(
                  tooltip: 'Actualizar referencias',
                  onPressed: _model.loading ? null : () => _load(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (page != null) ...[
              const SizedBox(height: 16),
              _filter<int>(
                label: 'Categoría',
                value: _model.categoryId,
                options: {null: 'Todas las categorías', ...page.categories},
                onChanged: (value) {
                  _model.categoryId = value;
                  unawaited(_load(firstPage: true));
                },
              ),
              const SizedBox(height: 16),
              _filter<ReferenceStatus>(
                label: 'Estado',
                value: _model.status,
                options: {
                  null: 'Todos los estados',
                  for (final status in ReferenceStatus.values)
                    status: status.label,
                },
                onChanged: (value) {
                  _model.status = value;
                  unawaited(_load(firstPage: true));
                },
              ),
              const SizedBox(height: 16),
              _filter<bool>(
                label: 'Orden',
                value: _model.descending,
                options: const {false: 'Nombre A a Z', true: 'Nombre Z a A'},
                onChanged: (value) {
                  _model.descending = value ?? false;
                  unawaited(_load(firstPage: true));
                },
              ),
            ],
            const SizedBox(height: 16),
            if (_model.loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(
                    semanticsLabel: 'Cargando referencias',
                  ),
                ),
              )
            else if (_model.error case final error?)
              _message(
                context,
                icon: Icons.cloud_off_outlined,
                text: error,
                actionLabel: 'Reintentar',
                action: () => _load(),
              )
            else if (page == null || page.references.isEmpty)
              _message(
                context,
                icon: Icons.eco_outlined,
                text: hasCategories
                    ? 'No se encontraron referencias.'
                    : 'Crea una categoría antes de registrar referencias.',
                actionLabel: hasCategories
                    ? 'Limpiar filtros'
                    : 'Actualizar referencias',
                action: hasCategories ? _clearFilters : () => _load(),
              )
            else ...[
              Text(
                page.total == 1 ? '1 referencia' : '${page.total} referencias',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final reference in page.references)
                _ReferenceCard(
                  key: ValueKey(reference.id),
                  reference: reference,
                  category: page.categories[reference.categoryId] ?? '',
                  onEdit: _model.saving
                      ? null
                      : () => _openEditor(page.categories, reference),
                ),
              if (page.total > AdminCatalogService.pageSize)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      IconButton(
                        tooltip: 'Página anterior',
                        onPressed: _model.offset == 0
                            ? null
                            : () => _changePage(
                                _model.offset - AdminCatalogService.pageSize,
                              ),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text(
                        '${_model.offset + 1}–${_model.offset + page.references.length} de ${page.total}',
                      ),
                      IconButton(
                        tooltip: 'Página siguiente',
                        onPressed:
                            _model.offset + page.references.length >= page.total
                            ? null
                            : () => _changePage(
                                _model.offset + AdminCatalogService.pageSize,
                              ),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      );
    },
  );

  void _clearFilters() {
    _search.clear();
    _model.categoryId = null;
    _model.status = null;
    unawaited(_load(firstPage: true));
  }

  Widget _filter<T>({
    required String label,
    required T? value,
    required Map<T?, String> options,
    required ValueChanged<T?> onChanged,
  }) => AgroSelectField<T>(
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    options: [
      for (final option in options.entries)
        AgroSelectOption(option.key, option.value),
    ],
    onChanged: onChanged,
  );

  Widget _message(
    BuildContext context, {
    required IconData icon,
    required String text,
    required String actionLabel,
    required VoidCallback action,
  }) => Column(
    children: [
      const SizedBox(height: 24),
      Icon(icon, size: 64, color: Theme.of(context).colorScheme.outline),
      const SizedBox(height: 16),
      Text(text, textAlign: TextAlign.center),
      TextButton(onPressed: action, child: Text(actionLabel)),
    ],
  );
}

class _ReferenceCard extends StatelessWidget {
  const _ReferenceCard({
    super.key,
    required this.reference,
    required this.category,
    required this.onEdit,
  });

  final AdminCatalogReference reference;
  final String category;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) => Card(
    child: ExpansionTile(
      title: Text(reference.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$category · ${reference.status.label}'),
          if (reference.variety case final variety?) Text('Variedad: $variety'),
          Text('Fuente: ${reference.source.name}'),
        ],
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (reference.scientificName case final scientificName?)
          Text('Nombre científico: $scientificName'),
        if (reference.source.originalName case final originalName?)
          Text('Nombre en la fuente: $originalName'),
        if (reference.source.url case final url?) SelectableText(url),
        if (reference.aliases.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Sinónimos', style: Theme.of(context).textTheme.titleSmall),
          for (final alias in reference.aliases)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${alias.name} · ${alias.source.name}'),
                  if (alias.source.originalName case final originalName?)
                    Text('Nombre en la fuente: $originalName'),
                  if (alias.source.url case final url?) SelectableText(url),
                ],
              ),
            ),
        ],
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Editar referencia'),
        ),
      ],
    ),
  );
}
