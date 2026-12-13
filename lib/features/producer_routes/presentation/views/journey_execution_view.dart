import '../widgets/journey_design.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../viewmodels/journey_foreground_session.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../map/presentation/widgets/agro_map_panel.dart';
import '../../../map/presentation/widgets/map_attribution.dart';
import '../../data/models/journey_schedule.dart';
import '../viewmodels/journey_execution_viewmodel.dart';
import '../widgets/journey_calculation_summary.dart';
import '../widgets/journey_weather_button.dart';
import '../widgets/journey_gps_layer.dart';
import '../viewmodels/journey_tracking_viewmodel.dart';
import '../../../../core/widgets/permission_notice.dart';
import '../../data/repositories/journey_location_source.dart';
import '../widgets/journey_location_notice.dart';
import '../../data/repositories/journey_sharing_repository.dart';
import '../viewmodels/journey_sharing_viewmodel.dart';
import 'journey_share_form.dart';

class JourneyExecutionView extends StatefulWidget {
  const JourneyExecutionView({
    super.key,
    required this.model,
    this.showTiles = true,
    this.tracking,
    this.sharingRepository,
  });
  final JourneyExecutionViewModel model;
  final bool showTiles;

  /// La pantalla libera este modelo al cerrarse, incluso si se inyecta en QA.
  final JourneyTrackingViewModel? tracking;
  final JourneySharingRepository? sharingRepository;
  @override
  State<JourneyExecutionView> createState() => _JourneyExecutionViewState();
}

class _JourneyExecutionViewState extends State<JourneyExecutionView>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _map = MapController();
  final _panel = DraggableScrollableController();
  Timer? _tick;
  JourneyForegroundSession? _session;
  String? _owner;
  late final JourneyTrackingViewModel _gps;
  late final JourneySharingViewModel _sharing;
  late final _camera = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  VoidCallback? _cameraMove;
  bool _mapReady = false, _foreground = true, _visible = true;
  JourneyExecutionViewModel get model => widget.model;
  @override
  void initState() {
    super.initState();
    _session = widget.tracking == null && widget.sharingRepository == null
        ? context.read<JourneyForegroundSession?>()
        : null;
    _owner = _session?.account;
    _gps = _session?.gps ?? widget.tracking ?? JourneyTrackingViewModel();
    _sharing =
        _session?.sharing ??
        JourneySharingViewModel(
          widget.sharingRepository ?? JourneySharingRepository(),
          _gps,
        );
    WidgetsBinding.instance.addObserver(this);
    model.addListener(_syncTracking);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _syncTracking();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted &&
          _foreground &&
          _visible &&
          model.execution?.active == true) {
        setState(() {});
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _syncTracking();
  }

  void _syncTracking() {
    if (!_foreground || !_visible) _camera.stop();
    if (_session != null) {
      _session!.update(model.execution, owner: _owner, closing: model.closing);
      return;
    }
    _gps.configure(model.execution, foreground: _foreground && !model.closing);
    _sharing.configure(
      model.execution,
      foreground: _foreground && !model.closing,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncTracking();
    if (state == AppLifecycleState.resumed && !model.saving) {
      model.load(id: model.execution?.id);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    model.removeListener(_syncTracking);
    if (_session == null) {
      _sharing.dispose();
      _gps.dispose();
    }
    _camera.dispose();
    _tick?.cancel();
    _map.dispose();
    _panel.dispose();
    super.dispose();
  }

  void _followPosition(LatLng point) {
    if (_foreground &&
        _visible &&
        _mapReady &&
        !_camera.isAnimating &&
        _gps.followCamera) {
      _map.move(
        point,
        _map.camera.zoom.clamp(14.0, 17.0),
        offset: Offset(0, -_map.camera.nonRotatedSize.y * .15),
      );
    }
  }

  void _recenter() {
    final point = _gps.position;
    if (!_mapReady || point == null || !_gps.fresh) return;
    _gps.follow();
    final start = _map.camera.center, zoom = _map.camera.zoom;
    _camera.stop();
    if (_cameraMove != null) _camera.removeListener(_cameraMove!);
    void move() {
      final t = Curves.easeOutCubic.transform(_camera.value);
      _map.move(
        LatLng(
          start.latitude + (point.latitude - start.latitude) * t,
          start.longitude + (point.longitude - start.longitude) * t,
        ),
        zoom + (15 - zoom) * t,
        offset: Offset(0, -_map.camera.nonRotatedSize.y * .15),
      );
    }

    _cameraMove = move;
    _camera.addListener(move);
    if (MediaQuery.disableAnimationsOf(context)) {
      _camera.value = 1;
      move();
    } else {
      _camera.forward(from: 0);
    }
  }

  void _fitRoute(JourneyExecution e, double height) {
    if (!_mapReady) return;
    _camera.stop();
    final points =
        e.plan.calculation?.route.points ??
        e.plan.stops.map((s) => s.point).toList();
    if (points.length > 1) {
      _map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(points),
          padding: EdgeInsets.fromLTRB(32, 32, 32, height * .5 + 32),
          maxZoom: 16,
        ),
      );
    }
  }

  Widget _gpsSummary() => ListenableBuilder(
    listenable: _gps,
    builder: (context, _) {
      final estimate = _gps.estimate;
      final next = model.execution?.nextStop;
      final visiting =
          next != null &&
          model.execution!.actualStops[next].state == 'en_visita';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (visiting)
            const Text('Visita en curso. Confirma la salida cuando termines.')
          else if (estimate != null)
            Text(
              '${estimate.meters < 1000 ? '${estimate.meters.round()} m' : '${(estimate.meters / 1000).toStringAsFixed(1)} km'} · ≈ ${journeyDuration(estimate.seconds)} hasta la próxima parada',
            ),
          if (estimate?.near == true)
            const Text(
              'Estás cerca de la parada. Confirma la llegada manualmente.',
            ),
          if (_gps.fresh && _gps.offRoute)
            const Text(
              'Posible desvío. Puedes recalcular hasta la próxima parada.',
            ),
          if (_gps.message case final message?) Text(message),
          if (_gps.routeError case final error?) Text(error),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () {
                  if (_gps.running) {
                    _gps.pause();
                  } else if (!_gps.enabledInApp) {
                    showPermissionNotice(
                      context,
                      'Activa Ubicación para seguir tu recorrido.',
                    );
                  } else if (_gps.accessIssue ==
                          JourneyGpsAccess.deniedForever ||
                      _gps.accessIssue == JourneyGpsAccess.serviceOff) {
                    showJourneyLocationNotice(context, _gps.accessIssue!);
                  } else {
                    _gps.retry(requestPermission: true);
                  }
                },
                icon: Icon(_gps.running ? Icons.gps_off : Icons.gps_fixed),
                label: Text(_gps.running ? 'Pausar GPS' : 'Activar GPS'),
              ),
              if (_gps.permissionRequired)
                TextButton(
                  onPressed: () => showJourneyLocationNotice(
                    context,
                    _gps.accessIssue ?? JourneyGpsAccess.denied,
                  ),
                  child: const Text('Permisos'),
                ),
              if (_gps.offRoute ||
                  model.execution?.nextStop == 0 ||
                  _gps.recalculating)
                TextButton.icon(
                  onPressed: _gps.canRecalculate ? _gps.recalculate : null,
                  icon: const Icon(Icons.alt_route),
                  label: Text(
                    _gps.recalculating
                        ? 'Calculando…'
                        : 'Recalcular hasta próxima',
                  ),
                ),
            ],
          ),
          if (_gps.alternative != null)
            Text(
              'Acceso recalculado solo para esta sesión. El plan guardado permanece intacto.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      );
    },
  );

  Future<void> _confirm(String action) async {
    final finish = action == 'finalizar';
    final yes = await showJourneyDialog<bool>(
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
            style: finish ? null : JourneyDesign.destructiveFilled,
            child: Text(finish ? 'Finalizar' : 'Cancelar recorrido'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) await model.act(action);
  }

  Future<void> _skip(int stop) async {
    var reason = '';
    final result = await showJourneyDialog<String>(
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
              style: JourneyDesign.destructive,
              child: const Text('Cancelar recorrido'),
            ),
        ],
      ),
    );
  }

  Future<void> _editSharing(JourneyExecution e) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            JourneyShareForm(execution: e, repository: _sharing.repository),
      ),
    );
    if (mounted) {
      await _sharing.refresh();
      _syncTracking();
    }
  }

  Future<void> _locationSharing(bool enabled) async {
    if (enabled) {
      final yes = await showJourneyDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('¿Compartir tu ubicación actual?'),
          content: const Text(
            'Los compradores podrán ver dónde estás, incluso entre las paradas comerciales. Solo se enviará con la aplicación en primer plano y tu autorización; puedes revocarla cuando quieras.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Volver'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Autorizar ubicación'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    await _sharing.location(enabled);
  }

  Widget _sharingSummary() => ListenableBuilder(
    listenable: _sharing,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_sharing.authorization?.active == true)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Compartir ubicación con compradores'),
            subtitle: const Text(
              'Desactivado por defecto · solo esta ejecución',
            ),
            value: _sharing.sharingLocation,
            onChanged: _sharing.saving || model.saving || model.uncertain
                ? null
                : _locationSharing,
          ),
        if (_sharing.error case final error?) Text(error),
        if (_sharing.unavailable)
          const Text('Compartir visitas está pendiente de habilitación.'),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => ListenableBuilder(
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
      return PopScope<Object?>(
        canPop: !model.saving,
        child: Scaffold(
          appBar: AgroPageAppBar(
            title: e.plan.title,
            backEnabled: !model.saving,
            onBack: () => Navigator.maybePop(context),
            actions: [
              IconButton(
                tooltip: 'Compartir visitas comerciales',
                onPressed: model.saving ? null : () => _editSharing(e),
                icon: const Icon(Icons.share_outlined),
              ),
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
                          _mapReady = true;
                          _fitRoute(e, bounds.maxHeight);
                        },
                        onPositionChanged: (_, gesture) {
                          if (gesture) {
                            _camera.stop();
                            _gps.explore();
                          }
                        },
                      ),
                      children: [
                        if (widget.showTiles)
                          TileLayer(
                            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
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
                                    style: const TextStyle(
                                      color: AppColors.surface,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        ListenableBuilder(
                          listenable: _gps,
                          builder: (_, _) => PolylineLayer(
                            polylines: [
                              if (_gps.alternative case final route?)
                                Polyline(
                                  points: route.route.points,
                                  color: AppColors.primary,
                                  strokeWidth: 6,
                                ),
                            ],
                          ),
                        ),
                        JourneyGpsLayer(
                          model: _gps,
                          onAnimatedPosition: _followPosition,
                        ),
                      ],
                    ),
                  ),
                  const Positioned(top: 8, left: 8, child: MapAttribution()),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Material(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      child: ListenableBuilder(
                        listenable: _gps,
                        builder: (context, _) => Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: _gps.followCamera
                                  ? 'Siguiendo mi ubicación'
                                  : 'Volver a mi ubicación',
                              onPressed: _gps.fresh ? _recenter : null,
                              icon: Icon(
                                _gps.followCamera
                                    ? Icons.gps_fixed
                                    : Icons.my_location,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Ver recorrido completo',
                              onPressed: () {
                                _gps.explore();
                                _fitRoute(e, bounds.maxHeight);
                              },
                              icon: const Icon(Icons.route_outlined),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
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
                            if (e.active) _gpsSummary(),
                            if (e.active) _sharingSummary(),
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
                            Text(
                              'Confirmaciones manuales. GPS privado con la aplicación en primer plano. Estimaciones aproximadas sin tráfico en vivo; el plan y su historial no se alteran.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            JourneyWeatherButton(
                              readStops: () =>
                                  model.execution?.plan.stops ?? [],
                              readArrivals: () =>
                                  model.execution?.estimatedArrivals(
                                    model.now,
                                  ) ??
                                  [],
                              changes: model,
                              clock: () => model.now,
                              live: e.active,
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
