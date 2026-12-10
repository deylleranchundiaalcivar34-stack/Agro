import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../profile/presentation/widgets/profile_subpage.dart';
import '../../data/models/frequent_point.dart';
import '../../data/repositories/frequent_points_repository.dart';
import '../viewmodels/frequent_points_viewmodel.dart';
import 'frequent_point_form_view.dart';

class FrequentPointsView extends StatefulWidget {
  const FrequentPointsView({super.key, this.repository, this.showTiles = true});

  final FrequentPointsRepository? repository;
  final bool showTiles;

  @override
  State<FrequentPointsView> createState() => _FrequentPointsViewState();
}

class _FrequentPointsViewState extends State<FrequentPointsView> {
  late final _model = FrequentPointsViewModel(
    widget.repository ?? FrequentPointsRepository(),
  );

  @override
  void initState() {
    super.initState();
    _model.load();
  }

  @override
  void dispose() {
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
          return const Center(child: CircularProgressIndicator());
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
            FilledButton.icon(
              onPressed: _model.writing ? null : () => _openForm(),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Agregar punto'),
            ),
            const SizedBox(height: 16),
            if (_model.points.isEmpty)
              const Text(
                'Todavía no tienes puntos guardados.',
                textAlign: TextAlign.center,
              ),
            for (final point in _model.points)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(
                    Icons.lock_outline,
                    color: AppColors.primary,
                  ),
                  title: Text(point.name),
                  subtitle: Text(
                    '${point.coordinates.latitude.toStringAsFixed(5)}, '
                    '${point.coordinates.longitude.toStringAsFixed(5)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Editar punto',
                        onPressed: _model.writing
                            ? null
                            : () => _openForm(point),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        tooltip: 'Eliminar punto',
                        onPressed: _model.writing
                            ? null
                            : () => _confirmRemoval(point),
                        icon: const Icon(Icons.delete_outline),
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
