import 'package:latlong2/latlong.dart';

import '../widgets/journey_calculation_summary.dart';
import '../../../map/presentation/widgets/agro_map_panel.dart';
import '../widgets/journey_stops_layer.dart';
import '../../../../core/router/navigation.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../map/presentation/widgets/osm_tile_provider.dart';
import '../../../../core/widgets/agro_brand_loading.dart';
import '../widgets/journey_design.dart';
import '../widgets/journey_feedback.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../map/presentation/widgets/map_attribution.dart';
import '../../data/models/journey_schedule.dart';
import '../../data/models/shared_journey.dart';
import '../../data/repositories/journey_sharing_repository.dart';
import '../../data/repositories/visit_requests_repository.dart';
import '../viewmodels/journey_sharing_viewmodel.dart';
import 'journey_execution_view.dart' show executionStateLabel, stopStateLabel;
import 'visit_request_form.dart';
import 'visit_requests_view.dart';

class SharedJourneysView extends StatefulWidget {
  const SharedJourneysView({
    super.key,
    this.repository,
    this.showTiles = true,
    this.producerId,
    this.initialJourneyId,
    this.showLiveLocation = false,
    this.visitRequestsRepository,
  });
  final JourneySharingRepository? repository;
  final VisitRequestsRepository? visitRequestsRepository;
  final bool showTiles;
  final bool showLiveLocation;
  final String? producerId, initialJourneyId;
  @override
  State<SharedJourneysView> createState() => _SharedJourneysViewState();
}

class _SharedJourneysViewState extends State<SharedJourneysView>
    with WidgetsBindingObserver {
  late final model = SharedJourneysViewModel(
    widget.repository ?? JourneySharingRepository(),
    producerId: widget.producerId,
  );
  final map = MapController();
  final _panel = DraggableScrollableController();
  late String? selected = widget.initialJourneyId;
  bool foreground = true, visible = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible = TickerMode.valuesOf(context).enabled;
    model.visible(foreground && visible);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    model.visible(foreground && visible);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    model.dispose();
    _panel.dispose();
    map.dispose();
    super.dispose();
  }

  SharedJourneyPoint? _nextVisit(SharedJourney r) => r.points
      .where((p) => p.state != 'completada' && p.state != 'omitida')
      .firstOrNull;

  Future<void> _request(SharedJourney r) async {
    // Revalida revocaciones y cambios de estado antes de abrir el formulario.
    await model.load();
    if (!mounted) return;
    final current = model.rows.where((row) => row.id == r.id).firstOrNull;
    if (current == null || !current.acceptsRequests) return;
    await pushPageOnce(
      context,
      AgroPageRoute(
        builder: (_) => VisitRequestForm(
          journey: current,
          repository: widget.visitRequestsRepository,
          showTiles: widget.showTiles,
        ),
      ),
      rootNavigator: true,
    );
    if (mounted) await model.load();
  }

  LatLng? _liveLocation(SharedJourney r) =>
      widget.showLiveLocation ? r.visibleLocation(model.now) : null;

  Widget points(SharedJourney r) => Column(
    children: [
      for (var i = 0; i < r.points.length; i++)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            radius: 16,
            backgroundColor: AppColors.primarySurface,
            child: Text(
              String.fromCharCode(65 + i),
              style: const TextStyle(color: AppColors.primaryDark),
            ),
          ),
          title: Text(r.points[i].name),
          subtitle: Text(
            '${r.points[i].arrival == null ? 'Horario no compartido' : '${r.points[i].timeLabel} · ${EcuadorClock.format(r.points[i].arrival)} · Ecuador'} · ${stopStateLabel(r.points[i].state)}',
          ),
        ),
    ],
  );

  Widget locationStatus(SharedJourney r) {
    final live = _liveLocation(r);
    return Text(
      r.state != 'en_curso'
          ? 'Sin ubicación en vivo: recorrido ${executionStateLabel(r.state).toLowerCase()}.'
          : live == null
          ? (r.updated == null
                ? 'Ubicación no compartida.'
                : 'Ubicación no vigente. Última actualización: ${EcuadorClock.format(r.updated)}.')
          : 'Actualizada: ${EcuadorClock.format(r.updated)}:${EcuadorClock.wall(r.updated!).second.toString().padLeft(2, '0')} · aproximada',
      style: Theme.of(context).textTheme.bodySmall,
    );
  }

  void _focus(LatLng point, double height) {
    map.move(
      point,
      16,
      offset: Offset(
        0,
        -height *
            (_panel.isAttached ? _panel.size : AgroMapPanel.minimum(height)) /
            2,
      ),
    );
  }

  void _fit(SharedJourney r, double height) {
    final locations = r.points.map((p) => p.point).toList();
    final current = _liveLocation(r);
    if (current != null) locations.add(current);
    if (locations.isEmpty) return;
    if (locations.length == 1) {
      _focus(locations.single, height);
      return;
    }
    map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(locations),
        padding: EdgeInsets.fromLTRB(
          32,
          32,
          64,
          height *
                  (_panel.isAttached
                      ? _panel.size
                      : AgroMapPanel.minimum(height)) +
              24,
        ),
        maxZoom: 16,
      ),
    );
  }

  Widget detail(SharedJourney r) {
    if (r.points.isEmpty)
      return const JourneyFeedback('No hay visitas comerciales autorizadas.');
    return LayoutBuilder(
      builder: (context, bounds) => Stack(
        children: [
          FlutterMap(
            key: ValueKey(r.id),
            mapController: map,
            options: MapOptions(
              initialCenter: r.points.first.point,
              initialZoom: 13,
              onMapReady: () {
                if (!mounted ||
                    selected != r.id ||
                    !model.rows.any((row) => row.id == r.id))
                  return;
                _fit(r, bounds.maxHeight);
              },
            ),
            children: [
              if (widget.showTiles)
                TileLayer(
                  tileProvider: OsmTileProvider(),
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.agro.app.proyecto_agro',
                  tileDisplay: const TileDisplay.instantaneous(),
                ),
              JourneyStopsLayer(
                onSelect: (point) => _focus(point, bounds.maxHeight),
                points: r.points.map((p) => p.point).toList(),
                names: r.points.map((p) => p.name).toList(),
                states: r.points.map((p) => p.state).toList(),
              ),
              MarkerLayer(
                markers: [
                  if (_liveLocation(r) case final point?)
                    Marker(
                      point: point,
                      width: 28,
                      height: 28,
                      child: const CircleAvatar(
                        key: Key('shared-producer-location'),
                        backgroundColor: AppColors.info,
                        child: Icon(
                          Icons.agriculture,
                          size: 18,
                          color: AppColors.surface,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          Positioned(
            top: 8,
            right: 8,
            child: Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.showLiveLocation)
                    IconButton(
                      tooltip: 'Centrar ubicación autorizada',
                      onPressed: _liveLocation(r) == null
                          ? null
                          : () {
                              final point = _liveLocation(r);
                              if (point != null) {
                                _focus(point, bounds.maxHeight);
                              }
                            },
                      icon: const Icon(Icons.my_location),
                    ),
                  IconButton(
                    tooltip: 'Ver visitas autorizadas',
                    onPressed: () => _fit(r, bounds.maxHeight),
                    icon: const Icon(Icons.route_outlined),
                  ),
                ],
              ),
            ),
          ),
          AgroPanelControls(
            animation: _panel,
            builder: (context, _) => Positioned(
              left: 8,
              bottom:
                  8 +
                  bounds.maxHeight *
                      (_panel.isAttached
                          ? _panel.size
                          : AgroMapPanel.minimum(bounds.maxHeight)),
              child: const MapAttribution(),
            ),
          ),
          AgroMapPanel(
            controller: _panel,
            title: '${r.producer} · ${executionStateLabel(r.state)}',
            subtitle: _nextVisit(r) == null
                ? r.title
                : 'Próxima visita · ${_nextVisit(r)!.name}',
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverList.list(
                  children: [
                    Text(
                      r.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Inicio y finalización del recorrido: no compartidos.',
                    ),
                    const Text(
                      'El mapa muestra paradas publicadas; el trayecto completo no está compartido.',
                    ),
                    if (widget.showLiveLocation) locationStatus(r),
                    const SizedBox(height: 8),
                    if (_nextVisit(r) case final next?) ...[
                      Text('Próxima visita · ${next.name}'),
                      Text(
                        next.arrival == null
                            ? 'Horario no compartido'
                            : '${next.timeLabel} · ${EcuadorClock.format(next.arrival)} · Ecuador',
                      ),
                      const Divider(),
                    ],
                    points(r),
                  ],
                ),
              ),
            ],
            footer: r.acceptsRequests
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: FilledButton(
                      onPressed: model.loading ? null : () => _request(r),
                      child: const Text('Solicitar visita'),
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _producerRow(SharedJourney r) {
    final visit = _nextVisit(r);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        tileColor: AppColors.surface,
        shape: const RoundedRectangleBorder(borderRadius: AgroUi.corners),
        title: Text(r.producer, style: Theme.of(context).textTheme.titleMedium),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                AgroTag(
                  executionStateLabel(r.state),
                  muted: r.state != 'en_curso',
                ),
                Text(
                  visit == null
                      ? 'Sin visitas pendientes'
                      : visit.arrival == null
                      ? 'Horario no compartido'
                      : journeyNaturalTime(visit.arrival, now: model.now),
                ),
              ],
            ),
            if (visit != null) Text(visit.name),
            Text(
              '${r.points.length} visitas comerciales',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => setState(() => selected = r.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final chosen = model.rows.where((r) => r.id == selected).firstOrNull;
      return PopScope<Object?>(
        canPop: selected == null || widget.initialJourneyId != null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && selected != null) setState(() => selected = null);
        },
        child: Scaffold(
          appBar: AgroPageAppBar(
            neutral: false,
            title: chosen == null
                ? 'Recorridos compartidos'
                : 'Detalle del recorrido',
            onBack: () {
              if (selected != null && widget.initialJourneyId == null) {
                setState(() => selected = null);
              } else {
                Navigator.pop(context);
              }
            },
            actions: [
              IconButton(
                tooltip: 'Mis solicitudes de visita',
                icon: const Icon(Icons.event_available_outlined),
                onPressed: () => pushPageOnce(
                  context,
                  AgroPageRoute(
                    builder: (_) => VisitRequestsView(
                      repository: widget.visitRequestsRepository,
                      showTiles: widget.showTiles,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Actualizar visitas',
                onPressed: model.loading ? null : model.load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: SafeArea(
            child: selected != null
                ? (chosen == null
                      ? Center(
                          child: model.loading
                              ? const AgroBrandLoading(
                                  'Actualizando visitas…',
                                  compact: true,
                                )
                              : JourneyFeedback(
                                  model.error ?? 'Recorrido no disponible o acceso revocado.',
                                  isError: model.error != null,
                                  onRetry: model.load,
                                ),
                        )
                      : detail(chosen))
                : RefreshIndicator(
                    onRefresh: model.load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      children: [
                        const Text('Solo visitas comerciales autorizadas.'),
                        if (model.loading && model.rows.isEmpty)
                          const AgroBrandLoading('Cargando…', compact: true),
                        if (model.unavailable)
                          const Text(
                            'Los recorridos compartidos están pendientes de habilitación en el servidor.',
                          ),
                        if (model.error != null)
                          JourneyFeedback(model.error!, isError: true),
                        if (!model.loading &&
                            model.rows.isEmpty &&
                            !model.unavailable &&
                            model.error == null)
                          const JourneyFeedback(
                            'No hay recorridos compartidos disponibles.',
                          ),
                        for (final r in model.rows) _producerRow(r),
                      ],
                    ),
                  ),
          ),
        ),
      );
    },
  );
}
