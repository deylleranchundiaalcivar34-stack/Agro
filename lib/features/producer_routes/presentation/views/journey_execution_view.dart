import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../map/presentation/widgets/agro_map_panel.dart';
import '../../../map/presentation/widgets/map_attribution.dart';
import '../../data/models/journey_schedule.dart';
import '../viewmodels/journey_execution_viewmodel.dart';
import '../widgets/journey_calculation_summary.dart';

class JourneyExecutionView extends StatefulWidget {
  const JourneyExecutionView({
    super.key,
    required this.model,
    this.showTiles = true,
  });
  final JourneyExecutionViewModel model;
  final bool showTiles;
  @override
  State<JourneyExecutionView> createState() => _JourneyExecutionViewState();
}

class _JourneyExecutionViewState extends State<JourneyExecutionView>
    with WidgetsBindingObserver {
  final _map = MapController();
  final _panel = DraggableScrollableController();
  Timer? _tick;
  JourneyExecutionViewModel get model => widget.model;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && model.execution?.active == true) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !model.saving) {
      model.load(id: model.execution?.id);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _map.dispose();
    _panel.dispose();
    super.dispose();
  }

  Future<void> _confirm(String action) async {
    final finish = action == 'finalizar';
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          finish ? '¿Finalizar recorrido?' : '¿Cancelar recorrido activo?',
        ),
        content: Text(
          finish
              ? 'Se guardarán los tiempos reales y el historial de esta ejecución.'
              : 'Se conservarán las visitas registradas. Esta ejecución no podrá reanudarse.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(finish ? 'Finalizar' : 'Cancelar recorrido'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) await model.act(action);
  }

  Future<void> _skip(int stop) async {
    var reason = '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Omitir parada'),
        content: TextField(
          onChanged: (value) => reason = value,
          maxLength: 240,
          decoration: const InputDecoration(labelText: 'Motivo opcional'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, reason.trim()),
            child: const Text('Omitir'),
          ),
        ],
      ),
    );
    if (result != null && mounted) {
      await model.act(
        'omitir',
        stop: stop,
        reason: result.isEmpty ? null : result,
      );
    }
  }

  Widget _footer(JourneyExecution e, bool disabled) {
    final next = e.nextStop;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (e.active && next != null) ...[
            Text(
              'Próxima: ${String.fromCharCode(65 + next)} · ${e.plan.stops[next].name}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: disabled
                      ? null
                      : () => model.act(
                          e.actualStops[next].state == 'en_visita'
                              ? 'salir'
                              : 'llegar',
                          stop: next,
                        ),
                  child: Text(
                    e.actualStops[next].state == 'en_visita'
                        ? 'Registrar salida'
                        : 'Registrar llegada',
                  ),
                ),
                TextButton(
                  onPressed: disabled ? null : () => _skip(next),
                  child: const Text('Omitir parada'),
                ),
              ],
            ),
          ] else if (e.active)
            FilledButton(
              onPressed: disabled ? null : () => _confirm('finalizar'),
              child: const Text('Finalizar recorrido'),
            ),
          if (e.active)
            TextButton(
              onPressed: disabled ? null : () => _confirm('cancelar'),
              child: const Text('Cancelar recorrido'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final e = model.execution;
      if (e == null) {
        return Scaffold(
          appBar: const AgroPageAppBar(title: 'Ejecución del recorrido'),
          body: const Center(child: Text('No hay una ejecución seleccionada.')),
        );
      }
      final arrivals = e.estimatedArrivals(model.now);
      final disabled = model.loading || model.saving || model.uncertain;
      return Scaffold(
        appBar: AgroPageAppBar(
          title: e.plan.title,
          actions: [
            IconButton(
              tooltip: 'Actualizar ejecución',
              onPressed: model.saving ? null : () => model.load(id: e.id),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, bounds) => Stack(
              children: [
                Positioned.fill(
                  child: FlutterMap(
                    mapController: _map,
                    options: MapOptions(
                      initialCenter:
                          e.plan.stops.firstOrNull?.point ??
                          const LatLng(-1.67, -78.65),
                      initialZoom: 13,
                      onMapReady: () {
                        final points =
                            e.plan.calculation?.route.points ??
                            e.plan.stops.map((s) => s.point).toList();
                        if (points.length > 1) {
                          _map.fitCamera(
                            CameraFit.bounds(
                              bounds: LatLngBounds.fromPoints(points),
                              padding: EdgeInsets.fromLTRB(
                                32,
                                32,
                                32,
                                bounds.maxHeight * .5 + 32,
                              ),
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
                      if (e.plan.calculation case final calculation?)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: calculation.route.points,
                              color: AppColors.primary,
                              strokeWidth: 5,
                            ),
                          ],
                        ),
                      MarkerLayer(
                        markers: [
                          for (var i = 0; i < e.plan.stops.length; i++)
                            Marker(
                              point: e.plan.stops[i].point,
                              width: 36,
                              height: 36,
                              child: CircleAvatar(
                                backgroundColor:
                                    i < e.actualStops.length &&
                                        e.actualStops[i].state == 'omitida'
                                    ? Colors.grey
                                    : AppColors.primary,
                                child: Text(
                                  String.fromCharCode(65 + i),
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Positioned(top: 8, left: 8, child: MapAttribution()),
                AgroMapPanel(
                  controller: _panel,
                  title: 'Paradas · ${executionStateLabel(e.state)}',
                  initialExtent: .5,
                  footer: _footer(e, disabled),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      sliver: SliverList.list(
                        children: [
                          Text(
                            '${e.resolved}/${e.plan.stops.length} paradas resueltas · ${((e.plan.distanceMeters ?? 0) / 1000).toStringAsFixed(1)} km planificados',
                          ),
                          LinearProgressIndicator(
                            value: e.plan.stops.isEmpty
                                ? 0
                                : e.resolved / e.plan.stops.length,
                          ),
                          Text('Inicio real: ${journeyTime(e.startedAt)}'),
                          Text(
                            'Completadas: ${e.actualStops.where((s) => s.state == 'completada').length} · omitidas: ${e.actualStops.where((s) => s.state == 'omitida').length}',
                          ),
                          Text(
                            'Salida planificada: ${journeyTime(e.departure)} · fin planificado: ${journeyTime(e.end)}',
                          ),
                          Text(
                            'Duración planificada: ${journeyDuration(e.plan.durationSeconds ?? 0)} · real: ${executionDuration(e.elapsed(model.now)?.inSeconds ?? 0)}',
                          ),
                          Text(
                            '${e.finishedAt == null ? 'Fin estimado actualizado' : 'Fin real'}: ${journeyTime(e.estimatedEnd(model.now))}',
                          ),
                          if (model.loading || model.saving)
                            const Text('Actualizando…'),
                          if (model.error case final error?)
                            Text(
                              error,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          if (model.uncertain)
                            TextButton(
                              onPressed: model.saving ? null : model.retry,
                              child: const Text('Reintentar la misma acción'),
                            ),
                          const Text(
                            'Registro manual, sin seguimiento GPS. Las estimaciones conservan el trazado original, incluso al omitir visitas; sin tráfico en vivo.',
                            style: TextStyle(fontSize: 12),
                          ),
                          for (var i = 0; i < e.plan.stops.length; i++)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                radius: 16,
                                child: Text(String.fromCharCode(65 + i)),
                              ),
                              title: Text(e.plan.stops[i].name),
                              subtitle: Text(
                                [
                                  if (i < e.actualStops.length)
                                    stopStateLabel(e.actualStops[i].state),
                                  'Llegada planificada: ${journeyTime(e.plannedArrivals[i])}',
                                  '${i < e.actualStops.length && e.actualStops[i].arrivedAt != null ? 'Llegada real' : 'Llegada estimada'}: ${journeyTime(arrivals[i])}',
                                  if (i < e.actualStops.length &&
                                      e.actualStops[i].departedAt != null)
                                    'Salida real: ${journeyTime(e.actualStops[i].departedAt)}',
                                  if (i < e.actualStops.length &&
                                      e.actualStops[i].visitSeconds != null)
                                    'Permanencia real: ${executionDuration(e.actualStops[i].visitSeconds!)}',
                                  if (i < e.actualStops.length &&
                                      e.actualStops[i].reason != null)
                                    'Motivo: ${e.actualStops[i].reason}',
                                ].join('\n'),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

String executionStateLabel(String state) => switch (state) {
  'en_curso' => 'En curso',
  'finalizada' => 'Finalizado',
  'cancelada' => 'Cancelado',
  _ => 'Programado',
};
String executionDuration(num seconds) {
  final s = seconds.floor().clamp(0, 1000000000);
  return '${s ~/ 3600} h ${(s % 3600) ~/ 60} min ${s % 60} s';
}

String stopStateLabel(String state) => switch (state) {
  'en_visita' => 'En visita',
  'completada' => 'Completada',
  'omitida' => 'Omitida',
  'interrumpida' => 'Visita interrumpida',
  _ => 'Pendiente',
};
