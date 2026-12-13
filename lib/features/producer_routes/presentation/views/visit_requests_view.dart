import '../../../../core/widgets/agro_brand_loading.dart';
import '../widgets/journey_design.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_routes.dart';

import '../../../map/presentation/widgets/map_point_picker.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../data/models/journey_schedule.dart';
import '../../data/models/producer_journey.dart';
import '../../data/models/visit_request.dart';
import '../../data/repositories/producer_journeys_repository.dart';
import '../../data/repositories/visit_requests_repository.dart';
import '../viewmodels/visit_requests_viewmodel.dart';
import 'visit_request_form.dart';
import 'journey_planner_view.dart';

class VisitRequestsView extends StatefulWidget {
  const VisitRequestsView({
    super.key,
    this.requestId,
    this.repository,
    this.showTiles = true,
  });
  final String? requestId;
  final VisitRequestsRepository? repository;
  final bool showTiles;
  @override
  State<VisitRequestsView> createState() => _VisitRequestsViewState();
}

class _VisitRequestsViewState extends State<VisitRequestsView>
    with WidgetsBindingObserver {
  late final model = VisitRequestsViewModel(
    widget.repository ?? VisitRequestsRepository(),
    selectedId: widget.requestId,
  );
  bool foreground = true;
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
    model.visible(foreground && TickerMode.valuesOf(context).enabled);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    model.visible(foreground && TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    model.dispose();
    super.dispose();
  }

  Future<void> respond(VisitRequest r, String action) async {
    DateTime? time;
    if (action == 'alternativa') {
      time = await pickVisitTime(context, r.time);
      if (time == null || !mounted) return;
    } else {
      final confirmed = await showJourneyDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Confirmar respuesta'),
          content: Text(
            action == 'cancelar'
                ? 'Se cancelará la visita de ${r.name}. Si fue incorporada, se retirará del recorrido guardado y se avisará a la otra parte. Las salidas ya generadas conservarán su historial.'
                : '$action la solicitud de ${r.name}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Volver'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await model.run(() => model.repository.respond(r, action, time: time));
  }

  Future<void> incorporate(VisitRequest r) async {
    final repository = ProducerJourneysRepository();
    ProducerJourney? selected;
    final loaded = await model.run(() async {
      final rows = (await repository.listMine())
          .where((j) => j.status == 'borrador' && j.stops.length < 12)
          .toList();
      if (!mounted) return;
      selected = await showJourneyDialog<ProducerJourney>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Seleccionar borrador'),
          children: [
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Crea primero un borrador con espacio para otra parada.',
                ),
              ),
            for (final j in rows)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, j),
                child: Text('${j.title} · ${j.stops.length}/12 paradas'),
              ),
          ],
        ),
      );
    });
    if (!loaded || selected == null || !mounted) return;
    final ok = await model.run(
      () => model.repository.incorporate(r, selected!.id),
    );
    if (!ok || !mounted) return;
    ProducerJourney? updated;
    final found = await model.run(() async {
      updated = (await repository.listMine())
          .where((j) => j.id == selected!.id)
          .firstOrNull;
      if (updated == null) {
        throw StateError(
          'Actualiza Mis recorridos para abrir el borrador guardado.',
        );
      }
    });
    if (!found || !mounted) return;
    model.visible(false);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => JourneyPlannerView(
          draft: JourneyDraft(
            id: updated!.id,
            title: updated!.title,
            stops: updated!.stops,
            departure: updated!.departure,
          ),
          showTiles: widget.showTiles,
          recalculateOnOpen: true,
        ),
      ),
    );
    if (mounted) {
      model.visible(true);
    }
  }

  Widget card(VisitRequest r) {
    final actor = model.repository.account,
        responding = r.canAccept(actor ?? '');
    final enabled = !model.busy && !model.loading;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(r.name, style: Theme.of(context).textTheme.titleMedium),
            Text(VisitRequest.labels[r.state] ?? r.state),
            Text('${EcuadorClock.format(r.time)} · ${r.minutes} min · Ecuador'),
            if (r.incorporated)
              const Text(
                'Incorporada. Al cancelar se retira del recorrido guardado. Las salidas ya generadas conservan su historial.',
              ),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _VisitLocation(
                        request: r,
                        showTiles: widget.showTiles,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.place_outlined),
                  label: const Text('Ver ubicación'),
                ),
                if (responding) ...[
                  FilledButton(
                    onPressed: enabled ? () => respond(r, 'aceptar') : null,
                    child: const Text('Aceptar'),
                  ),
                  TextButton(
                    onPressed: enabled ? () => respond(r, 'rechazar') : null,
                    child: const Text('Rechazar'),
                  ),
                  TextButton(
                    onPressed: enabled ? () => respond(r, 'alternativa') : null,
                    child: const Text('Proponer horario'),
                  ),
                ],
                if (r.canCancel(actor ?? ''))
                  TextButton(
                    onPressed: enabled ? () => respond(r, 'cancelar') : null,
                    child: const Text('Cancelar solicitud'),
                  ),
                if (r.state == 'aceptada' &&
                    actor == r.producerId &&
                    !r.incorporated)
                  FilledButton.icon(
                    onPressed: enabled ? () => incorporate(r) : null,
                    icon: const Icon(Icons.add_road),
                    label: const Text('Incorporar y recalcular'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => PopScope<Object?>(
      canPop: !model.busy && Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !model.busy) context.go(AppRoutes.map);
      },
      child: Scaffold(
        appBar: AgroPageAppBar(
          title: 'Solicitudes de visita',
          backEnabled: !model.busy,
          onBack: () {
            if (Navigator.of(context).canPop()) {
              Navigator.pop(context);
            } else {
              context.go(AppRoutes.map);
            }
          },
          actions: [
            IconButton(
              tooltip: 'Actualizar solicitudes',
              onPressed: model.busy || model.loading ? null : model.load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: model.load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Visitas privadas entre comprador y productor. Los horarios son acordados; la llegada depende del recorrido.',
                ),
                if (model.loading || model.busy)
                  const AgroBrandLoading('Cargando…', compact: true),
                if (model.unavailable)
                  const Text(
                    'Solicitudes pendientes de habilitación en el servidor.',
                  ),
                if (model.error != null)
                  Text(
                    model.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (model.realtimeError != null) Text(model.realtimeError!),
                if (!model.loading && model.rows.isEmpty && !model.unavailable)
                  const Text(
                    'No hay solicitudes disponibles para esta cuenta.',
                  ),
                for (final r in model.rows) card(r),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _VisitLocation extends StatefulWidget {
  const _VisitLocation({required this.request, required this.showTiles});
  final VisitRequest request;
  final bool showTiles;
  @override
  State<_VisitLocation> createState() => _VisitLocationState();
}

class _VisitLocationState extends State<_VisitLocation> {
  final controller = MapController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => Scaffold(
    appBar: AgroPageAppBar(
      title: widget.request.name,
      onBack: () => Navigator.pop(context),
    ),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: MapPointPicker(
          controller: controller,
          initialCenter: widget.request.point,
          initialZoom: 16,
          onMapReady: () {},
          onSelect: (_) {},
          selectedPoint: widget.request.point,
          showTiles: widget.showTiles,
        ),
      ),
    ),
  );
}
