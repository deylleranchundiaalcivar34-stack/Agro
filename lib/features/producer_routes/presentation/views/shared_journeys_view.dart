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

  Widget points(SharedJourney r) => Column(
    children: [
      for (var i = 0; i < r.points.length; i++)
        ListTile(
          leading: CircleAvatar(
            radius: 16,
            child: Text(String.fromCharCode(65 + i)),
          ),
          title: Text(r.points[i].name),
          subtitle: Text(
            '${r.points[i].arrival == null ? 'Horario no compartido' : 'Llegada estimada: ${EcuadorClock.format(r.points[i].arrival)}'} · ${stopStateLabel(r.points[i].state)}',
          ),
        ),
    ],
  );
  Widget locationStatus(SharedJourney r) {
    final live = r.visibleLocation(model.now);
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Text(
        live == null
            ? (r.updated == null
                  ? 'Ubicación no compartida o señal caducada.'
                  : 'Señal no vigente. Última actualización: ${EcuadorClock.format(r.updated)}.')
            : 'Última ubicación: ${EcuadorClock.format(r.updated)}:${EcuadorClock.wall(r.updated!).second.toString().padLeft(2, '0')} · puede ser aproximada.',
      ),
    );
  }

  Widget detail(SharedJourney r) => Column(
    children: [
      ListTile(
        title: Text('${r.producer} · ${r.title}'),
        subtitle: Text(executionStateLabel(r.state)),
      ),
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
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.agro.app.proyecto_agro',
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
                            style: const TextStyle(color: AppColors.surface),
                          ),
                        ),
                      ),
                    if (r.visibleLocation(model.now) case final p?)
                      Marker(
                        point: p,
                        width: 28,
                        height: 28,
                        child: const CircleAvatar(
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
      locationStatus(r),
      Flexible(child: SingleChildScrollView(child: points(r))),
    ],
  );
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
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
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
                      padding: const EdgeInsets.all(16),
                      children: [
                        const Text(
                          'Solo visitas comerciales autorizadas por cada productor. No se muestra su recorrido privado.',
                        ),
                        if (model.loading)
                          const AgroBrandLoading('Cargando…', compact: true),
                        if (model.unavailable)
                          const Text(
                            'Los recorridos compartidos están pendientes de habilitación en el servidor.',
                          ),
                        if (model.error != null)
                          JourneyFeedback(model.error!, isError: true),
                        if (!model.loading &&
                            model.rows.isEmpty &&
                            !model.unavailable)
                          const JourneyFeedback(
                            'No hay recorridos compartidos disponibles.',
                          ),
                        for (final r in model.rows)
                          Card(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ListTile(
                                  title: Text(r.producer),
                                  subtitle: Text(r.title),
                                  trailing: Chip(
                                    label: Text(executionStateLabel(r.state)),
                                  ),
                                ),
                                points(r),
                                if (r.state == 'programada' ||
                                    r.state == 'en_curso')
                                  TextButton.icon(
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => VisitRequestForm(
                                          journey: r,
                                          showTiles: widget.showTiles,
                                        ),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.add_location_alt_outlined,
                                    ),
                                    label: const Text(
                                      'Solicitar visita comercial',
                                    ),
                                  ),
                                locationStatus(r),
                                TextButton(
                                  onPressed: () =>
                                      setState(() => selected = r.id),
                                  child: const Text(
                                    'Ver puntos autorizados en mapa',
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ),
      );
    },
  );
}
