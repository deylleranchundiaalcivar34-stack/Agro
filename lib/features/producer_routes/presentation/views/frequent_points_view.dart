import '../../../../core/widgets/agro_feedback.dart';
import '../../../../core/router/navigation.dart';
import '../widgets/journey_design.dart';
import '../widgets/journey_feedback.dart';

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
    pushPageOnce<void>(
      context,
      AgroPageRoute(
        builder: (_) => FrequentPointFormView(
          model: _model,
          point: point,
          showTiles: widget.showTiles,
        ),
      ),
    );
  }

  Future<void> _openLocation(FrequentPoint point) async {
    final edit = await pushPageOnce<bool>(
      context,
      AgroPageRoute(
        builder: (_) => FrequentPointLocation(
          point: point,
          showTiles: widget.showTiles,
          allowEditing: true,
        ),
      ),
    );
    if (mounted && edit == true && !_model.writing) _openForm(point);
  }

  Future<void> _confirmRemoval(FrequentPoint point) async {
    final confirmed = await showJourneyDialog<bool>(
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
            style: JourneyDesign.destructiveFilled,
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final error = await _model.remove(point.id);
    if (mounted && error != null) {
      ScaffoldMessenger.of(context)
          .showAgroSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => ProfileSubpage(
    neutral: false,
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
              child: JourneyFeedback(
                error,
                isError: true,
                onRetry: _model.load,
              ),
            ),
          );
        }
        return ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                const Icon(
                  Icons.lock_outline,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Solo tú puedes ver estos lugares.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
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
              textInputAction: TextInputAction.search,
              decoration:
                  AgroUi.search(
                    'Buscar un lugar guardado',
                    action: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Limpiar búsqueda',
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(() => _search.clear()),
                          ),
                  ).copyWith(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
            ),
            const SizedBox(height: 16),
            if (_model.points.isEmpty)
              const JourneyFeedback(
                'Todavía no tienes puntos guardados.',
                icon: Icons.add_location_alt_outlined,
              ),
            if (_model.points.isNotEmpty &&
                !_model.points.any(
                  (p) => p.name.toLowerCase().contains(
                    _search.text.trim().toLowerCase(),
                  ),
                ))
              const JourneyFeedback(
                'No hay lugares que coincidan con tu búsqueda.',
                icon: Icons.search_off,
              ),
            for (final point in _model.points.where(
              (p) => p.name.toLowerCase().contains(
                _search.text.trim().toLowerCase(),
              ),
            ))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  tileColor: AppColors.surface,
                  shape: const RoundedRectangleBorder(
                    borderRadius: AgroUi.corners,
                  ),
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
                  onTap: _model.writing ? null : () => _openLocation(point),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${placeTypes[point.details.type] ?? 'Otro'} · ${pointArea(point, _catalog)}',
                      ),
                      if (point.details.visitMinutes > 0)
                        Text(
                          '${point.details.visitMinutes} min de visita',
                          style: Theme.of(context).textTheme.bodySmall,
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
                        _openLocation(point);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'map', child: Text('Ver en mapa')),
                      PopupMenuItem(value: 'edit', child: Text('Editar punto')),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          'Eliminar punto',
                          style: TextStyle(color: AppColors.error),
                        ),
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
