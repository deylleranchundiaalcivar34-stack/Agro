import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/supabase_service.dart';
import '../../data/repositories/admin_products_repository.dart';
import '../../data/services/admin_products_service.dart';
import '../viewmodels/admin_products_viewmodel.dart';
import 'admin_product_detail_view.dart';

/// Lista las publicaciones mediante la RPC administrativa de solo lectura.
class AdminProductsView extends StatefulWidget {
  const AdminProductsView({super.key, this.viewModel});
  final AdminProductsViewModel? viewModel;
  @override
  State<AdminProductsView> createState() => _AdminProductsViewState();
}

class _AdminProductsViewState extends State<AdminProductsView> {
  late final AdminProductsViewModel model;
  final search = TextEditingController();
  Timer? debounce;
  @override
  void initState() {
    super.initState();
    model =
        widget.viewModel ??
        AdminProductsViewModel(
          AdminProductsRepository(AdminProductsService(SupabaseService())),
        );
    model.addListener(changed);
    model.load();
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    model.removeListener(changed);
    if (widget.viewModel == null) model.dispose();
    super.dispose();
  }

  void apply() {
    debounce?.cancel();
    model.query = search.text.trim();
    model.load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final page = model.page;
    return RefreshIndicator(
      onRefresh: () => model.load(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Publicaciones registradas',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          // Las cifras abarcan todos los resultados antes de filtrar por fase.
          if (page != null && !model.loading && !model.error)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final phase in AdminProductsViewModel.phases)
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
                      '$phase: ${page.counts[phase]}',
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
              labelText: 'Buscar producto o productor',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
              counterText: '',
            ),
            onChanged: (_) {
              debounce?.cancel();
              debounce = Timer(const Duration(milliseconds: 400), apply);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: model.category,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Categoría',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem<int>(value: null, child: Text('Todas')),
              for (final c in page?.categories ?? <Map<String, dynamic>>[])
                DropdownMenuItem<int>(
                  value: (c['id'] as num).toInt(),
                  child: Text(
                    c['nombre'] as String,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) {
              model.category = value;
              apply();
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: model.phase,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Fase comercial',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem<String>(value: null, child: Text('Todas')),
              for (final phase in AdminProductsViewModel.phases)
                DropdownMenuItem(
                  value: phase,
                  child: Text(phase, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) {
              model.phase = value;
              apply();
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: model.visible == null
                ? 'all'
                : model.visible!
                ? 'yes'
                : 'no',
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Visibilidad comercial',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('Todas')),
              DropdownMenuItem(value: 'yes', child: Text('Visible')),
              DropdownMenuItem(value: 'no', child: Text('Oculto')),
            ],
            onChanged: (value) {
              model.visible = value == 'all' ? null : value == 'yes';
              apply();
            },
          ),
          const SizedBox(height: 16),
          if (model.loading)
            const Center(child: CircularProgressIndicator())
          else if (model.error)
            Column(
              children: [
                const Text('No se pudieron cargar las publicaciones.'),
                TextButton.icon(
                  onPressed: () => model.load(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
              ],
            )
          else if (page == null || page.products.isEmpty)
            Column(
              children: [
                const Text('No se encontraron publicaciones.'),
                TextButton.icon(
                  onPressed: () => model.load(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Actualizar'),
                ),
              ],
            )
          else ...[
            Row(
              children: [
                Expanded(child: Text('${page.total} resultados')),
                IconButton(
                  tooltip: 'Actualizar',
                  onPressed: () => model.load(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            for (final product in page.products)
              Card(
                child: InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AdminProductDetailView(product: product),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: AdminProductImage(
                            url: product.photos.isEmpty
                                ? null
                                : product.photos.first,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                product.name,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                'Productor: ${product.producer.isEmpty ? 'No disponible' : product.producer}',
                              ),
                              Text('Cantidad: ${product.amount}'),
                              if (!product.organic && product.price != null)
                                Text(
                                  'Precio: \$${product.price!.toStringAsFixed(2)}',
                                ),
                              Text(
                                product.phase,
                                style: const TextStyle(
                                  color: AppColors.primaryDark,
                                ),
                              ),
                              Text(product.visibility),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                  ),
                ),
              ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: model.offset > 0 ? () => model.previous() : null,
                  child: const Text('Anterior'),
                ),
                Text(
                  '${model.offset + 1}–${model.offset + page.products.length} de ${page.total}',
                ),
                TextButton(
                  onPressed: model.offset + page.products.length < page.total
                      ? () => model.next()
                      : null,
                  child: const Text('Siguiente'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
