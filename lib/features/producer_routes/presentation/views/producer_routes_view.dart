import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/widgets/agro_brand_loading.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../profile/presentation/widgets/profile_subpage.dart';
import '../../data/models/producer_journey.dart';
import '../../data/repositories/producer_journeys_repository.dart';
import '../viewmodels/producer_routes_viewmodel.dart';
import 'journey_planner_view.dart';

class ProducerRoutesView extends StatefulWidget {
  const ProducerRoutesView({
    super.key,
    this.repository,
    this.showTiles = true,
    this.openPlanner = false,
    this.initialPoint,
  });
  final ProducerJourneysRepository? repository;
  final bool showTiles;
  final bool openPlanner;
  final LatLng? initialPoint;
  @override
  State<ProducerRoutesView> createState() => _ProducerRoutesViewState();
}

class _ProducerRoutesViewState extends State<ProducerRoutesView> {
  late final _model = ProducerRoutesViewModel(
    widget.repository ?? ProducerJourneysRepository(),
  );
  int _section = 0;
  @override
  void initState() {
    super.initState();
    _model.load();
    if (widget.openPlanner) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _plan();
      });
    }
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _plan({JourneyDraft? draft, int? index}) async {
    final result = await Navigator.push<JourneyDraft>(
      context,
      MaterialPageRoute(
        builder: (_) => JourneyPlannerView(
          draft: draft,
          showTiles: widget.showTiles,
          initialPoint: widget.initialPoint,
          journeysRepository: _model.repository,
        ),
      ),
    );
    if (mounted && result != null) {
      if (result.id != null) {
        if (index != null) _model.drafts.removeAt(index);
        await _model.load();
        if (!mounted) return;
      } else {
        _model.keep(result, index: index);
      }
      setState(() => _section = 1);
    }
  }

  String _date(DateTime? d) => d == null
      ? 'Sin fecha de salida'
      : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  Widget _empty(String title, String body) => AgroPanel(
    padding: const EdgeInsets.all(12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.route_outlined, size: 28, color: AppColors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(body, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );
  Widget _card(ProducerJourney j) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: AgroPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  j.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Chip(
                label: Text(switch (j.status) {
                  'borrador' => 'Borrador',
                  'publicado' => 'Programado',
                  _ => 'Cancelado',
                }),
              ),
            ],
          ),
          Text(
            _date(j.departure),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < j.stops.length && i < 5; i++)
                CircleAvatar(
                  radius: 15,
                  backgroundColor: AppColors.primarySurface,
                  child: Text(
                    String.fromCharCode(65 + i),
                    style: const TextStyle(color: AppColors.primaryDark),
                  ),
                ),
              if (j.stops.length > 5) Text('+${j.stops.length - 5}'),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '${j.stops.length} paradas'
            '${j.distanceMeters == null ? '' : ' · ${(j.distanceMeters! / 1000).toStringAsFixed(1)} km'}'
            '${j.durationSeconds == null ? '' : ' · ${(j.durationSeconds! / 60).round()} min'}',
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _plan(
              draft: JourneyDraft(
                id: j.status == 'borrador' ? j.id : null,
                title: j.status == 'borrador' ? j.title : 'Copia de ${j.title}',
                stops: j.stops,
                departure: j.departure,
                calculation: j.calculation,
              ),
            ),
            icon: Icon(
              j.status == 'borrador'
                  ? Icons.edit_outlined
                  : Icons.copy_outlined,
            ),
            label: Text(
              j.status == 'borrador'
                  ? 'Editar borrador'
                  : 'Abrir copia en planificador',
            ),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => ProfileSubpage(
    title: 'Mis recorridos',
    child: ListenableBuilder(
      listenable: _model,
      builder: (context, _) {
        final journeys = _model.journeys
            .where(
              (j) => _section == 1
                  ? j.status == 'borrador'
                  : _section == 2
                  ? j.status == 'cancelado' ||
                        (j.departure?.isBefore(DateTime.now()) ?? false)
                  : j.status == 'publicado' &&
                        (j.departure?.isAfter(DateTime.now()) ?? false),
            )
            .toList();
        return RefreshIndicator(
          onRefresh: _model.load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Planifica tus visitas comerciales',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'Organiza tus lugares y el orden de tus paradas de forma privada.',
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _plan(),
                icon: const Icon(Icons.add),
                label: const Text('Crear recorrido'),
              ),
              const SizedBox(height: 12),
              AgroPanel(
                padding: EdgeInsets.zero,
                onTap: () => context.push(AppRoutes.frequentPoints),
                child: const ListTile(
                  leading: Icon(
                    Icons.bookmarks_outlined,
                    color: AppColors.primary,
                  ),
                  title: Text('Puntos frecuentes'),
                  subtitle: Text(
                    'Tus lugares guardados · solo tú puedes verlos',
                  ),
                  trailing: Icon(Icons.chevron_right),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Próxima salida',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (_model.loading)
                const AgroBrandLoading(
                  'Cargando tus recorridos…',
                  compact: true,
                )
              else if (_model.next case final next?)
                _card(next)
              else
                _empty(
                  'Sin salidas programadas',
                  'Puedes empezar organizando un borrador con tus paradas.',
                ),
              if (_model.error case final error?)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: AgroPanel(
                    child: Column(
                      children: [
                        Text(error),
                        TextButton(
                          onPressed: _model.load,
                          child: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text('Tus planes', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < 3; i++)
                    ChoiceChip(
                      label: Text(['Guardados', 'Borradores', 'Historial'][i]),
                      selected: _section == i,
                      onSelected: (_) => setState(() => _section = i),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_section == 1) ...[
                if (_model.drafts.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'En esta sesión · se perderán al salir de Mis recorridos.',
                    ),
                  ),
                for (var i = 0; i < _model.drafts.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AgroPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      onTap: () => _plan(draft: _model.drafts[i], index: i),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.edit_note_outlined,
                          color: AppColors.primary,
                        ),
                        title: Text(_model.drafts[i].title),
                        subtitle: Text(
                          '${_model.drafts[i].stops.length} paradas · borrador de sesión',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                      ),
                    ),
                  ),
              ],
              for (final journey in journeys) _card(journey),
              if (!_model.loading &&
                  journeys.isEmpty &&
                  (_section != 1 || _model.drafts.isEmpty))
                _empty(
                  _section == 2
                      ? 'Sin recorridos anteriores'
                      : 'Aún no hay recorridos en esta sección',
                  'Los planes guardados aparecerán aquí. Crea un recorrido para organizar tus próximas visitas.',
                ),
            ],
          ),
        );
      },
    ),
  );
}
