import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/supabase_service.dart';
import '../../data/repositories/admin_categories_repository.dart';
import '../../data/services/admin_categories_service.dart';
import '../viewmodels/admin_categories_viewmodel.dart';

/// Presenta categorías y dependencias en una consulta administrativa de solo lectura.
class AdminCategoriesView extends StatefulWidget {
  const AdminCategoriesView({super.key, this.viewModel});
  final AdminCategoriesViewModel? viewModel;

  @override
  State<AdminCategoriesView> createState() => _AdminCategoriesViewState();
}

class _AdminCategoriesViewState extends State<AdminCategoriesView> {
  late final AdminCategoriesViewModel model;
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

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    model.removeListener(_changed);
    if (widget.viewModel == null) model.dispose();
    super.dispose();
  }

  // Recarga la búsqueda visible incluso si aún está pendiente el temporizador.
  Future<void> _refresh() {
    debounce?.cancel();
    return model.search(search.text);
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
          Text('Categorías', style: Theme.of(context).textTheme.headlineSmall),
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
          TextField(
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
          ),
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
            Column(
              children: [
                const Text('No se encontraron categorías.'),
                TextButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Actualizar'),
                ),
              ],
            )
          else ...[
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _refresh,
                icon: const Icon(Icons.refresh),
                label: const Text('Actualizar'),
              ),
            ),
            for (final category in result.categories)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        category.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text('Productos: ${category.products}'),
                      Text('Recomendaciones: ${category.recommendations}'),
                      if (category.products > 0 || category.recommendations > 0)
                        const Text(
                          'Tiene dependencias asociadas.',
                          style: TextStyle(color: AppColors.primaryDark),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
