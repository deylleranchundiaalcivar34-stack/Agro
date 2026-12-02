import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../viewmodels/products_viewmodel.dart';

/// Presenta alternativas de aprovechamiento para el producto.
class OrganicRecommendations extends StatefulWidget {
  const OrganicRecommendations({super.key, required this.categoryId});
  final int categoryId;
  @override
  State<OrganicRecommendations> createState() => _OrganicRecommendationsState();
}

/// Carga y actualiza las recomendaciones organicas.
class _OrganicRecommendationsState extends State<OrganicRecommendations> {
  late Future<List<Map<String, dynamic>>> _recommendations;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _recommendations = context
        .read<ProductsViewModel>()
        .getOrganicRecommendations(widget.categoryId);
  }

  @override
  void didUpdateWidget(covariant OrganicRecommendations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.categoryId != widget.categoryId) _load();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Recomendaciones de aprovechamiento',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 12),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _recommendations,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Column(
                  children: [
                    const Text('No pudimos cargar las recomendaciones.'),
                    TextButton(
                      onPressed: () => setState(_load),
                      child: const Text('Reintentar'),
                    ),
                  ],
                );
              }
              final rows = snapshot.data ?? [];
              if (rows.isEmpty) {
                return const Text(
                  'No hay recomendaciones disponibles para esta categoría.',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows
                    .map(
                      (row) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              row['titulo_recomendacion'] as String? ?? '',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              row['descripcion_proceso'] as String? ?? '',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              );
            },
          ),
        ],
      ),
    ),
  );
}
