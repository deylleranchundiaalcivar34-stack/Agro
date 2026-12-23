import '../widgets/journey_inline_weather.dart';
import '../../../../core/widgets/agro_brand_loading.dart';
import '../widgets/journey_stops_layer.dart';
import '../../../../core/router/navigation.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../map/presentation/widgets/osm_tile_provider.dart';
import '../widgets/journey_feedback.dart';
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
  Object? _mapKey;
  Widget? _mapSurface;
  Widget _keepMap(Object key, Widget Function() build) {
    if (_mapKey != key || _mapSurface == null) {
      _mapKey = key;
      _mapSurface = build();
    }
    return _mapSurface!;
  }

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
        offset: Offset(
          0,
          -_map.camera.nonRotatedSize.y *
              (_panel.isAttached
                  ? _panel.size
                  : AgroMapPanel.minimum(_map.camera.nonRotatedSize.y)) /
              2,
        ),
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
        offset: Offset(
          0,
          -_map.camera.nonRotatedSize.y *
              (_panel.isAttached
                  ? _panel.size
                  : AgroMapPanel.minimum(_map.camera.nonRotatedSize.y)) /
              2,
        ),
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
          padding: EdgeInsets.fromLTRB(
            32,
            32,
            32,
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
  }

  void _toggleGps() {
    if (_gps.running) {
      _gps.pause();
    } else if (!_gps.enabledInApp) {
      showPermissionNotice(
        context,
        'Activa Ubicación para seguir tu recorrido.',
      );
    } else if (_gps.accessIssue == JourneyGpsAccess.deniedForever ||
        _gps.accessIssue == JourneyGpsAccess.serviceOff) {
      showJourneyLocationNotice(context, _gps.accessIssue!);
    } else {
      _gps.retry(requestPermission: true);
    }
  }

  Widget _gpsSummary() => ListenableBuilder(
    listenable: _gps,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_gps.estimate?.near == true)
          const Text('Estás cerca. Confirma la llegada manualmente.'),
        if (_gps.fresh && _gps.offRoute)
          const Text('Posible desvío. Puedes recalcular desde Opciones.'),
        if (_gps.message case final message?) Text(message),
        if (!_gps.running)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _toggleGps,
              icon: const Icon(Icons.my_location_outlined),
              label: const Text('Habilitar GPS'),
            ),
          ),
        if (_gps.routeError case final error?)
          JourneyFeedback(error, isError: true),
        if (_gps.alternative != null)
          Text(
            'Acceso recalculado para esta sesión.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    ),
  );

  Future<void> _weather() async {
    await pushPageOnce(
      context,
      AgroPageRoute(
        builder: (_) => JourneyWeatherView(
          readStops: () => model.execution?.plan.stops ?? [],
          readArrivals: () =>
              model.execution?.estimatedArrivals(model.now) ?? [],
          changes: model,
          clock: () => model.now,
          live: model.execution?.active == true,
        ),
      ),
    );
  }

  Widget _options(JourneyExecution e, bool disabled) => ListenableBuilder(
    listenable: Listenable.merge([_gps, _sharing]),
    builder: (context, _) => PopupMenuButton<String>(
      tooltip: 'Opciones del recorrido activo',
      enabled: !disabled && !_sharing.saving,
      onSelected: (action) async {
        switch (action) {
          case 'weather':
            await _weather();
          case 'share':
            await _editSharing(e);
          case 'location':
            await _locationSharing(!_sharing.sharingLocation);
          case 'gps':
            _toggleGps();
          case 'permissions':
            showJourneyLocationNotice(
              context,
              _gps.accessIssue ?? JourneyGpsAccess.denied,
            );
          case 'recalculate':
            await _gps.recalculate();
          case 'skip':
            if (e.nextStop != null) await _skip(e.nextStop!);
          case 'cancel':
            await _confirm('cancelar');
          case 'refresh':
            await model.load(id: e.id);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'weather', child: Text('Clima por parada')),
        const PopupMenuItem(
          value: 'share',
          child: Text('Compartir visitas comerciales'),
        ),
        if (e.active && _sharing.authorization?.active == true)
          PopupMenuItem(
            value: 'location',
            child: Text(
              _sharing.sharingLocation
                  ? 'Dejar de compartir ubicación'
                  : 'Compartir mi ubicación',
            ),
          ),
        if (e.active)
          PopupMenuItem(
            value: 'gps',
            child: Text(_gps.running ? 'Pausar GPS' : 'Activar GPS'),
          ),
        if (e.active && _gps.permissionRequired)
          const PopupMenuItem(
            value: 'permissions',
            child: Text('Permisos de ubicación'),
          ),
        if (e.active &&
            (_gps.offRoute || e.nextStop == 0 || _gps.recalculating))
          PopupMenuItem(
            value: 'recalculate',
            enabled: _gps.canRecalculate,
            child: Text(
              _gps.recalculating ? 'Calculando…' : 'Recalcular hasta próxima',
            ),
          ),
        if (e.active && e.nextStop != null)
          const PopupMenuItem(value: 'skip', child: Text('Omitir parada')),
        const PopupMenuItem(
          value: 'refresh',
          child: Text('Actualizar ejecución'),
        ),
        if (e.active)
          const PopupMenuItem(
            value: 'cancel',
            child: Text(
              'Cancelar recorrido',
              style: TextStyle(color: AppColors.error),
            ),
          ),
      ],
    ),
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

  Widget _metric(IconData icon, String value, String label, double width) =>
      Container(
        width: width,
        constraints: const BoxConstraints(minWidth: 96),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: AppColors.primary),
            const SizedBox(height: 6),
            Text(
              value,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );

  Widget _footer(JourneyExecution e, bool disabled) {
    final next = e.nextStop;
    if (!e.active || next == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Próxima parada · ${String.fromCharCode(65 + next)} · ${e.plan.stops[next].name}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          ListenableBuilder(
            listenable: _gps,
            builder: (context, _) {
              final estimate = _gps.estimate;
              final visiting = e.actualStops[next].state == 'en_visita';
              final arrival = estimate == null
                  ? e.estimatedArrivals(model.now)[next]
                  : model.now.add(Duration(seconds: estimate.seconds.ceil()));
              return Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  if (visiting)
                    const Text('Visita en curso')
                  else ...[
                    Text(
                      'Llegada estimada: ${journeyTime(arrival)}',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.primaryDark,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (estimate != null)
                      Text(
                        '${estimate.meters < 1000 ? '${estimate.meters.round()} m' : '${(estimate.meters / 1000).toStringAsFixed(1)} km'} · ≈ ${journeyDuration(estimate.seconds)} restantes',
                      ),
                  ],
                ],
              );
            },
          ),
          JourneyWeatherLine(index: next, hideUnavailable: true),
        ],
      ),
    );
  }

  Widget _primaryAction(JourneyExecution e, bool disabled) {
    final next = e.nextStop;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: SizedBox(
        width: double.infinity,
        child: next == null
            ? FilledButton(
                onPressed: disabled ? null : () => _confirm('finalizar'),
                child: const Text('Finalizar'),
              )
            : FilledButton(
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
                      : 'Llegué',
                ),
              ),
      ),
    );
  }

  Future<void> _editSharing(JourneyExecution e) async {
    await pushPageOnce(
      context,
      AgroPageRoute(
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
    listenable: Listenable.merge([_sharing, _gps]),
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_sharing.authorization?.location != true)
          const Text(
            'GPS privado. Compartir paradas no comparte tu ubicación.',
          ),
        if (_sharing.authorization?.active == true)
          AgroTag(
            _sharing.sharingLocation
                ? (_gps.fresh
                      ? 'Ubicación compartida'
                      : 'Ubicación autorizada · sin señal reciente')
                : 'Visitas compartidas · ubicación privada',
            multiline: true,
          ),
        if (_sharing.error case final error?)
          JourneyFeedback(error, isError: true),
        if (_sharing.unavailable)
          const Text('Compartir visitas está pendiente de habilitación.'),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => JourneyDesign(
    builder: (context) => JourneyWeatherScope(
      readStops: () => model.execution?.plan.stops ?? [],
      readArrivals: () => model.execution?.estimatedArrivals(model.now) ?? [],
      changes: model,
      live: true,
      child: _buildJourneyContent(context),
    ),
  );

  Widget _buildJourneyContent(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final e = model.execution;
      if (e == null) {
        return Scaffold(
          appBar: const AgroPageAppBar(
            neutral: false,
            title: 'Ejecución del recorrido',
          ),
          body: const Center(child: Text('No hay una ejecución seleccionada.')),
        );
      }
      final arrivals = e.estimatedArrivals(model.now);
      final disabled = model.loading || model.saving || model.uncertain;
      return PopScope<Object?>(
        canPop: !model.saving,
        child: Scaffold(
          appBar: AgroPageAppBar(
            neutral: false,
            title: e.plan.title,
            backEnabled: !model.saving,
            onBack: () => Navigator.maybePop(context),
            actions: [_options(e, disabled)],
          ),
          body: SafeArea(
            top: false,
            child: LayoutBuilder(
              builder: (context, bounds) => Stack(
                children: [
                  Positioned.fill(
                    child: _keepMap(
                      (e, bounds.maxHeight, Theme.of(context)),
                      () => FlutterMap(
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
                              tileProvider: OsmTileProvider(),
                              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                              userAgentPackageName:
                                  'com.agro.app.proyecto_agro',
                              tileDisplay: const TileDisplay.instantaneous(),
                            ),
                          if (e.plan.calculation case final calculation?)
                            PolylineLayer(
                              polylines: [
                                Polyline(
                                  points: calculation.route.points,
                                  color: AppColors.primary,
                                  strokeWidth: 4.5,
                                  borderStrokeWidth: 2,
                                  borderColor: AppColors.surface,
                                ),
                              ],
                            ),
                          JourneyStopsLayer(
                            onSelect: (point) {
                              _gps.explore();
                              _camera.stop();
                              _map.move(
                                point,
                                16,
                                offset: Offset(
                                  0,
                                  -bounds.maxHeight *
                                      (_panel.isAttached
                                          ? _panel.size
                                          : AgroMapPanel.minimum(
                                              bounds.maxHeight,
                                            )) /
                                      2,
                                ),
                              );
                            },
                            points: e.plan.stops.map((s) => s.point).toList(),
                            names: e.plan.stops.map((s) => s.name).toList(),
                            states: e.actualStops.map((s) => s.state).toList(),
                            next: e.nextStop,
                          ),
                          ListenableBuilder(
                            listenable: _gps,
                            builder: (_, _) => PolylineLayer(
                              polylines: [
                                if (_gps.alternative case final route?)
                                  Polyline(
                                    points: route.route.points,
                                    color: AppColors.primary,
                                    strokeWidth: 5,
                                    borderStrokeWidth: 2,
                                    borderColor: AppColors.surface,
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
                    title: executionStateLabel(e.state),
                    initialExtent: 0,
                    persistentFooter: e.active
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _footer(e, disabled),
                              _primaryAction(e, disabled),
                            ],
                          )
                        : null,
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        sliver: SliverList.list(
                          children: [
                            if (e.active) _gpsSummary(),
                            if (e.active) _sharingSummary(),
                            LayoutBuilder(
                              builder: (context, bounds) {
                                final stacked =
                                    MediaQuery.textScalerOf(context).scale(14) >
                                        22 ||
                                    bounds.maxWidth < 300;
                                final width = stacked
                                    ? bounds.maxWidth
                                    : (bounds.maxWidth - 16) / 3;
                                return Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    _metric(
                                      Icons.route_outlined,
                                      '${((e.plan.distanceMeters ?? 0) / 1000).toStringAsFixed(1)} km',
                                      'Distancia',
                                      width,
                                    ),
                                    _metric(
                                      Icons.schedule_outlined,
                                      journeyDuration(
                                        e.plan.durationSeconds ?? 0,
                                      ),
                                      'Duración prevista',
                                      width,
                                    ),
                                    _metric(
                                      Icons.flag_outlined,
                                      journeyTime(e.estimatedEnd(model.now)),
                                      e.finishedAt == null
                                          ? 'Fin estimado'
                                          : 'Fin real',
                                      width,
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 12),
                            Text(
                              e.elapsed(model.now) == null
                                  ? 'Tiempo real: sin inicio registrado'
                                  : 'Tiempo real · ${executionDuration(e.elapsed(model.now)!.inSeconds)}',
                            ),
                            if (e.active &&
                                (e.elapsed(model.now)?.inDays ?? 0) >= 1)
                              Text(
                                'El recorrido sigue abierto desde ${journeyTime(e.startedAt)}. El tiempo incluye el periodo sin actividad registrada.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            Text(
                              executionDelayLabel(e, model.now),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            Text(
                              'Progreso · ${e.resolved}/${e.plan.stops.length} resueltas',
                            ),
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value: e.plan.stops.isEmpty
                                  ? 0
                                  : e.resolved / e.plan.stops.length,
                              minHeight: 3,
                            ),
                            const SizedBox(height: 16),
                            ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              title: const Text('Detalles de horarios'),
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 16),
                                  child: Wrap(
                                    spacing: 16,
                                    runSpacing: 8,
                                    children: [
                                      Text(
                                        'Inicio real: ${journeyTime(e.startedAt)}',
                                      ),
                                      Text(
                                        '${e.finishedAt == null ? 'Fin estimado actualizado' : 'Fin real'}: ${journeyTime(e.estimatedEnd(model.now))}',
                                      ),
                                      Text(
                                        e.elapsed(model.now) == null
                                            ? 'Tiempo real: sin inicio registrado'
                                            : 'Tiempo real: ${executionDuration(e.elapsed(model.now)!.inSeconds)}',
                                      ),
                                      Text(
                                        'Salida planificada: ${journeyTime(e.departure)} · fin planificado: ${journeyTime(e.end)}',
                                      ),
                                      Text(
                                        'Completadas: ${e.actualStops.where((s) => s.state == 'completada').length} · omitidas: ${e.actualStops.where((s) => s.state == 'omitida').length}',
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 32),
                            if (model.loading || model.saving)
                              const AgroBrandLoading(
                                'Actualizando…',
                                compact: true,
                              ),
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
                              'Paradas y horarios',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 8),
                            for (var i = 0; i < e.plan.stops.length; i++)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    CircleAvatar(
                                      radius: 15,
                                      backgroundColor: i == e.nextStop
                                          ? AppColors.primary
                                          : AppColors.primarySurface,
                                      foregroundColor: i == e.nextStop
                                          ? AppColors.surface
                                          : AppColors.primaryDark,
                                      child: Icon(
                                        i == e.nextStop
                                            ? Icons.navigation_outlined
                                            : e.actualStops[i].state ==
                                                  'completada'
                                            ? Icons.check_rounded
                                            : e.actualStops[i].state ==
                                                  'omitida'
                                            ? Icons.skip_next_rounded
                                            : Icons.place_outlined,
                                        size: 18,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${String.fromCharCode(65 + i)} · ${e.plan.stops[i].name}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '${i == e.nextStop ? 'Próxima · ' : ''}${i < e.actualStops.length ? stopStateLabel(e.actualStops[i].state) : ''} · visita ${e.plan.stops[i].visitMinutes} min',
                                          ),
                                          Text(
                                            '${i < e.actualStops.length && e.actualStops[i].arrivedAt != null ? 'Llegada real' : 'Llegada estimada'} ${journeyTime(arrivals[i])}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                          ExpansionTile(
                                            tilePadding: EdgeInsets.zero,
                                            title: const Text(
                                              'Horarios de la parada',
                                            ),
                                            children: [
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Planificada ${journeyTime(e.plannedArrivals[i])}',
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .bodySmall,
                                                  ),
                                                  if (i <
                                                          e
                                                              .actualStops
                                                              .length &&
                                                      e
                                                              .actualStops[i]
                                                              .departedAt !=
                                                          null)
                                                    Text(
                                                      'Salida real ${journeyTime(e.actualStops[i].departedAt)}',
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .bodySmall,
                                                    ),
                                                  if (i <
                                                          e
                                                              .actualStops
                                                              .length &&
                                                      e
                                                              .actualStops[i]
                                                              .visitSeconds !=
                                                          null)
                                                    Text(
                                                      'Permanencia real ${executionDuration(e.actualStops[i].visitSeconds!)}',
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .bodySmall,
                                                    ),
                                                  if (i <
                                                          e
                                                              .actualStops
                                                              .length &&
                                                      e.actualStops[i].reason !=
                                                          null)
                                                    Text(
                                                      'Motivo: ${e.actualStops[i].reason}',
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ),
                                          JourneyWeatherLine(
                                            index: i,
                                            hideUnavailable: true,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const Text(
                              'Clima por horario estimado · Open-Meteo',
                              style: TextStyle(color: AppColors.textSecondary),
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
  return '${s >= 86400 ? '${s ~/ 86400} d ' : ''}${(s >= 86400 ? s % 86400 : s) ~/ 3600} h ${(s % 3600) ~/ 60} min ${s % 60} s';
}

String executionDelayLabel(JourneyExecution e, DateTime now) {
  final comparison = e.finishedAt ?? (e.active ? now : null);
  if (comparison == null) return 'Retraso: sin fin real registrado';
  final delay = comparison.difference(e.end);
  if (delay <= Duration.zero)
    return e.active
        ? 'Fin planificado aún no superado'
        : 'Finalizó sin retraso respecto al fin planificado';
  return e.finishedAt == null
      ? 'Fin planificado superado por ${executionDuration(delay.inSeconds)} · sigue abierto'
      : 'Retraso respecto al fin planificado: ${executionDuration(delay.inSeconds)}';
}

String stopStateLabel(String state) => switch (state) {
  'en_visita' => 'En visita',
  'completada' => 'Completada',
  'omitida' => 'Omitida',
  'interrumpida' => 'Visita interrumpida',
  _ => 'Pendiente',
};
