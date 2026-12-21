import '../widgets/journey_calculation_summary.dart';
import '../../../../core/router/navigation.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../widgets/journey_feedback.dart';
import '../../../../core/widgets/agro_brand_loading.dart';
import '../widgets/journey_design.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_routes.dart';

import '../../../map/presentation/widgets/map_point_picker.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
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
    if (model.busy || model.loading) return;
    DateTime? time;
    if (action == 'alternativa') {
      time = await pickVisitTime(context, r.time);
      if (time == null || !mounted) return;
      if (!time.isAfter(DateTime.now())) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Elige una fecha y hora futuras para proponer la visita.',
            ),
          ),
        );
        return;
      }
    } else {
      final confirmed = await showJourneyDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(switch (action) {
            'aceptar' => '¿Aceptar visita?',
            'rechazar' => '¿Rechazar visita?',
            _ => '¿Cancelar visita?',
          }),
          content: Text(
            action == 'cancelar'
                ? 'Se cancelará la visita de ${r.name}. Si fue incorporada, se retirará del recorrido guardado y se avisará a la otra parte. Las salidas ya generadas conservarán su historial.'
                : '${r.name} · ${journeyNaturalTime(r.time)}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Volver'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: action == 'aceptar'
                  ? null
                  : JourneyDesign.destructiveFilled,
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
    if (model.busy || model.loading) return;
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
          title: const Text('Incorporar al recorrido'),
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Text(
                'La visita se añadirá al final y se recalculará la ruta.',
              ),
            ),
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
    await pushPageOnce(
      context,
      AgroPageRoute(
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

  Future<void> _action(VisitRequest r, String action) async {
    if (model.busy || model.loading) return;
    if (action == 'map') {
      await pushPageOnce(
        context,
        AgroPageRoute(
          builder: (_) =>
              _VisitLocation(request: r, showTiles: widget.showTiles),
        ),
      );
    } else {
      await respond(r, action);
    }
  }

  Widget card(VisitRequest r) {
    final actor = model.repository.account ?? '',
        responding = r.canAccept(model.repository.account ?? '');
    final enabled = !model.busy && !model.loading;
    final producer = actor == r.producerId;
    final role = producer ? 'Comprador' : 'Productor';
    final name = producer ? r.buyerName : r.producerName;
    final (icon, color) = switch (r.state) {
      'aceptada' => (Icons.check_circle_outline, AppColors.primary),
      'rechazada' => (Icons.cancel_outlined, AppColors.error),
      'cancelada' => (Icons.block, AppColors.textSecondary),
      'alternativa' => (Icons.event_repeat_outlined, AppColors.info),
      _ => (Icons.schedule, AppColors.warningText),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    name == null || name.isEmpty ? role : '$role · $name',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Opciones de visita ${r.name}',
                  enabled: enabled,
                  onSelected: (action) => _action(r, action),
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'map',
                      child: Text('Ver ubicación'),
                    ),
                    if (r.canCancel(actor))
                      const PopupMenuItem(
                        value: 'cancelar',
                        child: Text(
                          'Cancelar solicitud',
                          style: TextStyle(color: AppColors.error),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            Text(r.name),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(icon, color: color, size: 20),
                AgroTag(
                  VisitRequest.labels[r.state] ?? 'Estado no disponible',
                  muted: r.state != 'aceptada',
                  multiline: true,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('${journeyNaturalTime(r.time)} · ${r.minutes} min · Ecuador'),
            if (r.message?.isNotEmpty == true)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Mensaje del comprador'),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SelectableText(r.message!),
                  ),
                ],
              ),
            if (r.state == 'pendiente' && r.proposerId == actor)
              const Text('Esperando respuesta'),
            if (r.state == 'alternativa')
              Text(
                r.proposerId == actor
                    ? 'Esperando respuesta al horario propuesto'
                    : 'Te han propuesto este horario',
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: AppColors.info),
              ),
            if (r.incorporated)
              const Text('Incorporada al recorrido guardado.'),
            if (r.state == 'aceptada' && producer && !r.incorporated)
              const Text('Lista para incorporar a un recorrido.'),
            if (responding)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton(
                    onPressed: enabled ? () => respond(r, 'aceptar') : null,
                    child: Text(
                      r.state == 'alternativa' ? 'Aceptar horario' : 'Aceptar',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: enabled ? () => respond(r, 'alternativa') : null,
                    icon: const Icon(Icons.edit_calendar_outlined),
                    label: const Text('Proponer otro horario'),
                  ),
                  TextButton(
                    onPressed: enabled ? () => respond(r, 'rechazar') : null,
                    style: JourneyDesign.destructive,
                    child: const Text('Rechazar'),
                  ),
                ],
              ),
            if (r.state == 'aceptada' && producer && !r.incorporated)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.icon(
                  onPressed: enabled ? () => incorporate(r) : null,
                  icon: const Icon(Icons.add_road),
                  label: const Text('Incorporar al recorrido'),
                ),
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
          neutral: false,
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
                const Text('Tus solicitudes son privadas.'),
                if (model.rows.isEmpty && (model.loading || model.busy))
                  const AgroBrandLoading('Cargando…', compact: true),
                if (model.unavailable)
                  const Text(
                    'Solicitudes pendientes de habilitación en el servidor.',
                  ),
                if (model.error ?? model.realtimeError case final error?)
                  JourneyFeedback(
                    error,
                    isError: true,
                    onRetry: model.busy || model.loading ? null : model.load,
                  ),
                if (!model.loading && model.rows.isEmpty && !model.unavailable)
                  const JourneyFeedback(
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
      neutral: false,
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
          readOnly: true,
        ),
      ),
    ),
  );
}
