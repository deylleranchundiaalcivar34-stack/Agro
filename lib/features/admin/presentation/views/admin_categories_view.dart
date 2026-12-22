import '../../../../core/widgets/agro_feedback.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/phase_proposal.dart';
import '../../data/models/admin_category.dart';
import '../../data/models/admin_commercial_rule.dart';
import '../../data/repositories/admin_categories_repository.dart';
import '../../data/services/admin_categories_service.dart';
import '../viewmodels/admin_categories_viewmodel.dart';
import '../viewmodels/admin_commercial_rules_viewmodel.dart';
import 'admin_commercial_rules_view.dart';

/// Gestiona las categorías desde la sección administrativa.
class AdminCategoriesView extends StatefulWidget {
  const AdminCategoriesView({
    super.key,
    this.viewModel,
    this.catalogRevision = 0,
    this.rulesViewModel,
    this.rulesEnabled,
  });
  final AdminCategoriesViewModel? viewModel;
  final int catalogRevision;
  final AdminCommercialRulesViewModel? rulesViewModel;
  final bool? rulesEnabled;

  @override
  State<AdminCategoriesView> createState() => _AdminCategoriesViewState();
}

class _AdminCategoriesViewState extends State<AdminCategoriesView> {
  late final AdminCategoriesViewModel model;
  AdminCommercialRulesViewModel? _ownedRulesModel;
  final search = TextEditingController();
  Timer? debounce;

  @override
  void initState() {
    super.initState();
    model =
        widget.viewModel ??
        AdminCategoriesViewModel(
          AdminCategoriesRepository(AdminCategoriesService(SupabaseService())),
        );
    model.addListener(_changed);
    model.load();
  }

  @override
  void didUpdateWidget(covariant AdminCategoriesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.catalogRevision != widget.catalogRevision) {
      unawaited(_refresh());
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    model.removeListener(_changed);
    _ownedRulesModel?.dispose();
    if (widget.viewModel == null) model.dispose();
    super.dispose();
  }

  Future<void> _openRules(AdminCategory category) async {
    if (!canAccessAdminCommercialRules(context)) return;
    final rulesModel =
        widget.rulesViewModel ??
        (_ownedRulesModel ??= createAdminCommercialRulesViewModel(context));
    await showAdminScopeRulesDialog(
      context,
      scope: AdminRuleScope.category(id: category.id, label: category.name),
      viewModel: rulesModel,
      enabled: widget.rulesEnabled ?? assistedPhasesEnabled,
    );
  }

  // Recarga la búsqueda visible incluso si aún está pendiente el temporizador.
  Future<void> _refresh() {
    debounce?.cancel();
    return model.search(search.text);
  }

  // Mantiene la búsqueda visible al guardar y avisa cuando se confirma la escritura.
  Future<void> _openEditor([AdminCategory? category]) async {
    if (debounce?.isActive ?? false) unawaited(_refresh());
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CategoryEditor(model: model, category: category),
    );
    if (!mounted || saved != true) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showAgroSnackBar(
        SnackBar(
          content: Text(
            category == null ? 'Categoría creada.' : 'Categoría actualizada.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final result = model.result;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: model.saving ? null : () => _openEditor(),
              icon: const Icon(Icons.add),
              label: const Text('Nueva categoría'),
            ),
          ),
          const SizedBox(height: 12),
          // Los contadores abarcan todas las categorías, incluso durante una búsqueda.
          if (result != null && !model.loading && !model.error)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final label in [
                  'Total: ${result.total}',
                  'Con productos: ${result.withProducts}',
                  'Sin productos: ${result.withoutProducts}',
                ])
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primarySurface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: AppColors.primaryDark),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          _buildSearch(),
          const SizedBox(height: 16),
          if (model.loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else if (model.error)
            Column(
              children: [
                const Text('No se pudieron cargar las categorías.'),
                TextButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
              ],
            )
          else if (result == null || result.categories.isEmpty)
            const Center(child: Text('No se encontraron categorías.'))
          else
            for (final category in result.categories) _buildCard(category),
          if (!model.loading &&
              !model.error &&
              (result?.categories.any(
                    (category) => category.references == null,
                  ) ??
                  false))
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Conteo de referencias no disponible'),
            ),
        ],
      ),
    );
  }

  // Bloquea la eliminación si hay dependencias protegidas o falta el conteo de referencias.
  Future<void> _confirmDelete(AdminCategory category) async {
    if (model.saving ||
        category.hasDependencies ||
        category.references == null) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Eliminar categoría'),
        content: Text(
          '¿Eliminar «${category.name}»? Esta acción es permanente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || model.saving) return;
    if (debounce?.isActive ?? false) unawaited(_refresh());
    final failure = await model.delete(category.id);
    if (mounted) _showDeleteMessage(failure ?? 'Categoría eliminada.');
  }

  void _showDeleteMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showAgroSnackBar(SnackBar(content: Text(message)));
  }

  // Coloca la recarga junto a la búsqueda si queda espacio para el texto.
  Widget _buildSearch() {
    final field = TextField(
      controller: search,
      maxLength: 200,
      decoration: const InputDecoration(
        labelText: 'Buscar por nombre',
        prefixIcon: Icon(Icons.search),
        border: OutlineInputBorder(),
        counterText: '',
      ),
      onChanged: (value) {
        debounce?.cancel();
        debounce = Timer(
          const Duration(milliseconds: 400),
          () => model.search(value),
        );
      },
    );
    final refresh = IconButton(
      tooltip: 'Actualizar',
      onPressed: _refresh,
      icon: const Icon(Icons.refresh),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final minWidth = 124 + MediaQuery.textScalerOf(context).scale(100);
        if (constraints.maxWidth >= minWidth) {
          return Row(
            children: [
              Expanded(child: field),
              refresh,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [field, refresh],
        );
      },
    );
  }

  // El candado señala relaciones existentes. La edición del nombre sigue disponible.
  Widget _buildCard(AdminCategory category) {
    final dependencies = [
      if (category.products > 0) 'publicaciones comerciales',
      if (category.recommendations > 0) 'recomendaciones',
      if ((category.references ?? 0) > 0) 'referencias del catálogo agrícola',
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Wrap(
                    spacing: 12,
                    children: [
                      Text('Publicaciones comerciales: ${category.products}'),
                      Text('Recomendaciones: ${category.recommendations}'),
                      if (category.references case final count?)
                        Text('Referencias del catálogo: $count'),
                    ],
                  ),
                  if (dependencies.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.lock_outline,
                            color: AppColors.primaryDark,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Eliminación bloqueada por ${dependencies.join(' y ')}.',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: AppColors.primaryDark),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if ((widget.rulesEnabled ?? assistedPhasesEnabled) &&
                canAccessAdminCommercialRules(context))
              IconButton(
                tooltip: 'Reglas comerciales de ${category.name}',
                onPressed: model.saving ? null : () => _openRules(category),
                icon: const Icon(Icons.tune_outlined),
              ),
            IconButton(
              tooltip: 'Editar ${category.name}',
              onPressed: model.saving ? null : () => _openEditor(category),
              icon: const Icon(Icons.edit_outlined),
            ),
            if (category.references != null && !category.hasDependencies)
              IconButton(
                tooltip: 'Eliminar ${category.name}',
                color: AppColors.error,
                onPressed: model.saving ? null : () => _confirmDelete(category),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
      ),
    );
  }
}

/// Usa el mismo formulario para crear o renombrar una categoría existente.
class _CategoryEditor extends StatefulWidget {
  const _CategoryEditor({required this.model, this.category});
  final AdminCategoriesViewModel model;
  final AdminCategory? category;

  @override
  State<_CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<_CategoryEditor> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.category?.name);
  bool saving = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  // Bloquea el formulario mientras la RPC y la recarga están en curso.
  Future<void> _submit() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    final failure = await widget.model.save(
      id: widget.category?.id,
      name: name.text,
    );
    if (!mounted) return;
    if (failure == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      saving = false;
      error = failure;
    });
  }

  @override
  Widget build(BuildContext context) {
    final length = AdminCategoriesViewModel.trimOuterWhitespace(name.text)
        .runes
        .length;
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        scrollable: true,
        title: Text(
          widget.category == null ? 'Nueva categoría' : 'Editar categoría',
        ),
        content: Form(
          key: form,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: name,
                enabled: !saving,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nombre',
                  errorMaxLines: 3,
                ),
                validator: AdminCategoriesViewModel.validateName,
                onChanged: (_) => setState(() => error = null),
                onFieldSubmitted: (_) => _submit(),
              ),
              Text(
                '$length/${AdminCategoriesViewModel.maxNameLength}',
                textAlign: TextAlign.end,
              ),
              if (error case final message?)
                Text(
                  message,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (saving) const LinearProgressIndicator(),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: saving ? null : _submit,
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }
}
