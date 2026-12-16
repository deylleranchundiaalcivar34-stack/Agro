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
import '../viewmodels/journey_sharing_viewmodel.dart';
import 'journey_execution_view.dart' show executionStateLabel, stopStateLabel;
import 'visit_request_form.dart';
import 'visit_requests_view.dart';

class SharedJourneysView extends StatefulWidget {
  const SharedJourneysView({super.key, this.repository, this.showTiles = true});
  final JourneySharingRepository? repository;
  final bool showTiles;
  @override
  State<SharedJourneysView> createState() => _SharedJourneysViewState();
}

class _SharedJourneysViewState extends State<SharedJourneysView>
    with WidgetsBindingObserver {
  late final model = SharedJourneysViewModel(
    widget.repository ?? JourneySharingRepository(),
  );
  final map = MapController();
  String? selected;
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
    map.dispose();
    super.dispose();
  }

  SharedJourneyPoint? _nextVisit(SharedJourney r) => r.points
      .where((p) => p.state != 'completada' && p.state != 'omitida')
      .firstOrNull;

  Future<void> _request(SharedJourney r) => pushPageOnce(
    context,
    AgroPageRoute(
      builder: (_) => VisitRequestForm(journey: r, showTiles: widget.showTiles),
    ),
  );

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
            '${r.points[i].arrival == null ? 'Horario no compartido' : EcuadorClock.format(r.points[i].arrival)} · ${stopStateLabel(r.points[i].state)}',
          ),
        ),
    ],
  );

  Widget locationStatus(SharedJourney r) {
    final live = r.visibleLocation(model.now);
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

  Widget detail(SharedJourney r) {
    if (r.points.isEmpty) {
      return const JourneyFeedback('No hay visitas comerciales autorizadas.');
    }
    return LayoutBuilder(
      builder: (context, bounds) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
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
                          !model.rows.any((row) => row.id == r.id)) {
                        return;
                      }
                      final locations = r.points.map((p) => p.point).toList();
                      final current = r.visibleLocation(model.now);
                      if (current != null) locations.add(current);
                      if (locations.length > 1) {
                        map.fitCamera(
                          CameraFit.bounds(
                            bounds: LatLngBounds.fromPoints(locations),
                            padding: const EdgeInsets.all(40),
                            maxZoom: 16,
                          ),
                        );
                      }
                    },
                  ),
                  children: [
                    if (widget.showTiles)
                      TileLayer(
                        tileProvider: OsmTileProvider(),
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.agro.app.proyecto_agro',
                        tileDisplay: const TileDisplay.instantaneous(),
                      ),
                    MarkerLayer(
                      markers: [
                        for (var i = 0; i < r.points.length; i++)
                          Marker(
                            point: r.points[i].point,
                            width: 34,
                            height: 34,
                            child: CircleAvatar(
                              backgroundColor: AppColors.primary,
                              child: Text(
                                String.fromCharCode(65 + i),
                                style: const TextStyle(
                                  color: AppColors.surface,
                                ),
                              ),
                            ),
                          ),
                        if (r.visibleLocation(model.now) case final point?)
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
                const Positioned(left: 8, bottom: 8, child: MapAttribution()),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: bounds.maxHeight * .38),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    r.producer,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      AgroTag(
                        executionStateLabel(r.state),
                        muted: r.state != 'en_curso',
                      ),
                      Text(r.title),
                    ],
                  ),
                  const SizedBox(height: 8),
                  locationStatus(r),
                  points(r),
                ],
              ),
            ),
          ),
          if (r.state == 'programada' || r.state == 'en_curso')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: FilledButton(
                onPressed: () => _request(r),
                child: const Text('Solicitar visita'),
              ),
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
                      : EcuadorClock.format(visit.arrival),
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
        canPop: selected == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && selected != null) setState(() => selected = null);
        },
        child: Scaffold(
          appBar: AgroPageAppBar(
            title: 'Recorridos compartidos',
            onBack: () {
              if (selected != null) {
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
                    builder: (_) =>
                        VisitRequestsView(showTiles: widget.showTiles),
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
                      ? const Center(
                          child: Text(
                            'Recorrido no disponible o acceso revocado.',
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
