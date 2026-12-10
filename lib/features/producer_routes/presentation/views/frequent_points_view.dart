import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_brand_loading.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../profile/presentation/widgets/profile_subpage.dart';
import '../../data/models/frequent_point.dart';
import '../../data/repositories/frequent_points_repository.dart';
import '../viewmodels/frequent_points_viewmodel.dart';
import 'frequent_point_form_view.dart';
import '../../../map/data/models/ecuador_administrative_catalog.dart';
import '../widgets/frequent_point_location.dart';

class FrequentPointsView extends StatefulWidget {
  const FrequentPointsView({super.key, this.repository, this.showTiles = true});

  final FrequentPointsRepository? repository;
  final bool showTiles;

  @override
  State<FrequentPointsView> createState() => _FrequentPointsViewState();
}

class _FrequentPointsViewState extends State<FrequentPointsView> {
  List<EcuadorProvince> _catalog = [];
  final _search = TextEditingController();
  late final _model = FrequentPointsViewModel(
    widget.repository ?? FrequentPointsRepository(),
  );

  @override
  void initState() {
    super.initState();
    _model.load();
    EcuadorAdministrativeCatalog.load()
        .then((rows) {
          if (mounted) setState(() => _catalog = rows);
        })
        .catchError((Object _) {});
  }

  @override
  void dispose() {
    _search.dispose();
    _model.dispose();
    super.dispose();
  }

  void _openForm([FrequentPoint? point]) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => FrequentPointFormView(
          model: _model,
          point: point,
          showTiles: widget.showTiles,
        ),
      ),
    );
  }

  Future<void> _confirmRemoval(FrequentPoint point) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Eliminar este punto?'),
        content: Text(point.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final error = await _model.remove(point.id);
    if (mounted && error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context) => ProfileSubpage(
    title: 'Puntos frecuentes',
    child: ListenableBuilder(
      listenable: _model,
      builder: (context, _) {
        if (_model.loading) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: AgroBrandLoading('Cargando tus puntos…'),
            ),
          );
        }
        if (_model.loadError case final error?) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error, textAlign: TextAlign.center),
                  TextButton(
                    onPressed: _model.load,
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            AgroPanel(
              color: AppColors.primarySurface,
              child: Row(
                children: [
                  const Icon(Icons.lock_outline, color: AppColors.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Tus lugares, solo para ti',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _model.writing ? null : () => _openForm(),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Agregar punto'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: AgroUi.search('Buscar un lugar guardado'),
            ),
            const SizedBox(height: 16),
            if (_model.points.isEmpty)
              const AgroPanel(
                child: Column(
                  children: [
                    Icon(
                      Icons.add_location_alt_outlined,
                      size: 28,
                      color: AppColors.primary,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Todavía no tienes puntos guardados.',
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Añade tu finca, un mercado o un lugar de visita desde el mapa.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            if (_model.points.isNotEmpty &&
                !_model.points.any(
                  (p) => p.name.toLowerCase().contains(
                    _search.text.trim().toLowerCase(),
                  ),
                ))
              const AgroPanel(
                child: Text('No hay lugares que coincidan con tu búsqueda.'),
              ),
            for (final point in _model.points.where(
              (p) => p.name.toLowerCase().contains(
                _search.text.trim().toLowerCase(),
              ),
            ))
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primarySurface,
                    child: Icon(
                      placeIcon(point.details.type),
                      color: AppColors.primary,
                    ),
                  ),
                  title: Text(
                    point.name,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FrequentPointLocation(
                        point: point,
                        showTiles: widget.showTiles,
                      ),
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${placeTypes[point.details.type] ?? 'Otro'} · ${pointArea(point, _catalog)}',
                      ),
                      if (point.details.reference case final reference?)
                        Text(
                          reference,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(Icons.schedule, size: 14),
                          const SizedBox(width: 4),
                          Text(
                            point.details.visitMinutes > 0
                                ? '${point.details.visitMinutes} min de visita'
                                : 'Duración sin especificar',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                  ),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Opciones de ${point.name}',
                    enabled: !_model.writing,
                    onSelected: (action) {
                      if (action == 'edit') {
                        _openForm(point);
                      } else if (action == 'delete') {
                        _confirmRemoval(point);
                      } else {
                        Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => FrequentPointLocation(
                              point: point,
                              showTiles: widget.showTiles,
                            ),
                          ),
                        );
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'map', child: Text('Ver en mapa')),
                      PopupMenuItem(value: 'edit', child: Text('Editar punto')),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('Eliminar punto'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
