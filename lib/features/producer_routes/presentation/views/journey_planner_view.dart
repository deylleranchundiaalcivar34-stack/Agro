import '../widgets/journey_inline_weather.dart';
import '../widgets/journey_stops_layer.dart';
import '../../../../core/router/navigation.dart';
import '../widgets/journey_feedback.dart';
import '../../../map/presentation/widgets/osm_tile_provider.dart';
import '../widgets/journey_design.dart';

import 'dart:math' as math;

import '../widgets/journey_calculation_summary.dart';
import '../widgets/journey_weather_button.dart';
import '../../data/repositories/journey_route_repository.dart';
import '../../data/models/journey_schedule.dart';
import '../widgets/journey_stop_tile.dart';

import 'package:geolocator/geolocator.dart';

import '../../../../core/behavior/device_features.dart';
import '../../data/repositories/journey_location_source.dart';
import '../widgets/journey_location_notice.dart';
import '../../data/repositories/producer_journeys_repository.dart';
import '../widgets/frequent_point_location.dart';

import '../../../map/presentation/widgets/agro_map_panel.dart';
import '../../../map/presentation/widgets/map_attribution.dart';

import '../widgets/journey_stop_editor.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../data/models/producer_journey.dart';
import '../../data/repositories/frequent_points_repository.dart';
import '../viewmodels/journey_planner_viewmodel.dart';

class JourneyPlannerView extends StatefulWidget {
  const JourneyPlannerView({
    super.key,
    this.draft,
    this.initialPoint,
    this.showTiles = true,
    this.pointsRepository,
    this.journeysRepository,
    this.routeRepository,
    this.recalculateOnOpen = false,
    this.readOnly = false,
    this.onStart,
    this.onSchedule,
  });
  final JourneyDraft? draft;
  final LatLng? initialPoint;
  final bool showTiles;
  final FrequentPointsRepository? pointsRepository;
  final ProducerJourneysRepository? journeysRepository;
  final JourneyRouteRepository? routeRepository;
  final bool recalculateOnOpen;
  final bool readOnly;
  final VoidCallback? onStart, onSchedule;
  @override
  State<JourneyPlannerView> createState() => _JourneyPlannerViewState();
}

class _JourneyPlannerViewState extends State<JourneyPlannerView>
    with SingleTickerProviderStateMixin {
  late final _model = JourneyPlannerViewModel(draft: widget.draft);
  late final _repository =
      widget.journeysRepository ?? ProducerJourneysRepository();
  late final _routeRepository =
      widget.routeRepository ?? JourneyRouteRepository();
  late final _title = TextEditingController(text: _model.title);
  final _map = MapController();
  final _panel = DraggableScrollableController();
  late final _cameraAnimation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  bool _ready = false, _choosing = false, _leaving = false, _reading = false;
  LatLng? _currentPoint;
  DateTime? _positionAt;
  Future<LatLng?>? _locationRequest;
  bool _userMoved = false;
  int? _editingLocation;
  String? _fittedLocations;
  @override
  void initState() {
    super.initState();
    DeviceFeatures.instance.addListener(_locationPreferenceChanged);
    _model.addListener(_changed);
    if (!widget.readOnly) _model.checkPersistence(_repository);
    if (!widget.readOnly && widget.recalculateOnOpen) {
      _model.calculate(_routeRepository);
    }
  }

  void _changed() {
    if (mounted) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fit();
      });
    }
  }

  void _fit({bool force = false}) {
    if (!_ready || _model.stops.isEmpty || (_userMoved && !force)) return;
    final routePoints = _model.calculation?.route.points;
    final locations =
        _model.stops
            .map((s) => '${s.point.latitude},${s.point.longitude}')
            .toSet()
            .toList()
          ..sort();
    final signature =
        locations.join(';') + (routePoints?.hashCode.toString() ?? '');
    if (!force && _fittedLocations == signature) return;
    _cameraAnimation.stop();
    _fittedLocations = signature;
    if (_model.stops.length == 1) {
      _map.move(
        _model.stops.first.point,
        14,
        offset: Offset(
          0,
          -_map.camera.nonRotatedSize.y *
              (_panel.isAttached
                  ? _panel.size
                  : AgroMapPanel.minimum(_map.camera.nonRotatedSize.y)) /
              2,
        ),
      );
      return;
    }
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(
          routePoints ?? _model.stops.map((s) => s.point).toList(),
        ),
        padding: EdgeInsets.fromLTRB(
          48,
          24,
          48,
          _map.camera.nonRotatedSize.y *
                  (_panel.isAttached
                      ? _panel.size
                      : AgroMapPanel.minimum(_map.camera.nonRotatedSize.y)) +
              24,
        ),
        maxZoom: 16,
      ),
    );
  }

  @override
  void dispose() {
    DeviceFeatures.instance.removeListener(_locationPreferenceChanged);
    _model.removeListener(_changed);
    _model.dispose();
    _title.dispose();
    _cameraAnimation.dispose();
    _map.dispose();
    _panel.dispose();
    super.dispose();
  }

  Future<void> _exit([JourneyDraft? result]) async {
    if (!widget.readOnly &&
        result == null &&
        (_model.stops.isNotEmpty || _title.text.trim().isNotEmpty)) {
      final discard = await showJourneyDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('¿Descartar este borrador?'),
          content: const Text(
            'Los cambios de este plan todavía no se han guardado.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Seguir editando'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Descartar'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    if (!mounted) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, result);
    });
  }

  Future<void> _selectMapPoint(LatLng point) async {
    if (!_choosing) return;
    final index = _editingLocation;
    setState(() {
      _choosing = false;
      _editingLocation = null;
    });
    if (index != null) {
      final corrected = await _editStop(
        _model.stops[index].copyWith(point: point),
      );
      if (!mounted || corrected == null) return;
      _model.edit(index, corrected);
      _resizePanel(AgroMapPanel.maximum);
      return;
    }
    final stop = await _editStop(JourneyStop(name: '', point: point));
    if (mounted && stop != null) {
      _model.add(stop);
      _resizePanel(AgroMapPanel.maximum);
    }
  }

  void _resizePanel(double size) {
    if (!_panel.isAttached) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _panel.jumpTo(size);
    } else {
      _panel.animateTo(
        size,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<JourneyStop?> _editStop(JourneyStop stop) =>
      showJourneyDialog<JourneyStop>(
        context: context,
        builder: (_) => JourneyStopEditor(stop: stop),
      );

  Future<void> _frequent() async {
    if (_reading) return;
    setState(() => _reading = true);
    try {
      final fetched =
          await (widget.pointsRepository ?? FrequentPointsRepository())
              .listMine()
              .timeout(const Duration(seconds: 12));
      if (!mounted) return;
      final points = List.of(fetched);
      final nearbyOrigin =
          _currentPoint ??
          _model.stops.firstOrNull?.point ??
          widget.initialPoint;
      if (nearbyOrigin != null) {
        points.sort(
          (a, b) => const Distance()(
            nearbyOrigin,
            a.coordinates,
          ).compareTo(const Distance()(nearbyOrigin, b.coordinates)),
        );
      }
      final selected = await showModalBottomSheet<int>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        elevation: 0,
        builder: (c) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Tus puntos privados',
                style: Theme.of(c).textTheme.titleLarge,
              ),
            ),
            if (points.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Aún no tienes puntos frecuentes. Puedes añadir una parada desde el mapa.',
                ),
              ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: points.length,
                itemBuilder: (_, i) => ListTile(
                  leading: Icon(placeIcon(points[i].details.type)),
                  title: Text(points[i].name),
                  subtitle: Text(
                    nearbyOrigin == null
                        ? '${points[i].details.visitMinutes} min de visita'
                        : '${_nearbyDistance(nearbyOrigin, points[i].coordinates)} · distancia aproximada',
                  ),
                  trailing: const Icon(Icons.add),
                  onTap: () => Navigator.pop(c, i),
                ),
              ),
            ),
          ],
        ),
      );
      if (mounted && selected != null) {
        final p = points[selected];
        _model.add(
          JourneyStop(
            name: p.name,
            point: p.coordinates,
            frequentPointId: p.id,
            visitMinutes: p.details.visitMinutes,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudieron cargar tus puntos. Intenta de nuevo.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _addStop() async {
    FocusScope.of(context).unfocus();
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      elevation: 0,
      builder: (c) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              _model.stops.isEmpty ? 'Seleccionar origen' : 'Añadir parada',
            ),
          ),
          for (final option in [
            ('frequent', Icons.bookmark_outline, 'Punto frecuente'),
            ('map', Icons.add_location_alt_outlined, 'Seleccionar en el mapa'),
            (
              'gps',
              Icons.my_location,
              _model.stops.isEmpty
                  ? 'Mi ubicación como origen'
                  : 'Usar mi ubicación actual',
            ),
          ])
            ListTile(
              leading: Icon(option.$2, color: AppColors.primary),
              title: Text(option.$3),
              onTap: () => Navigator.pop(c, option.$1),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
    if (!mounted || !_model.canAdd) return;
    if (choice == 'frequent') {
      await _frequent();
    } else if (choice == 'map') {
      setState(() {
        _choosing = true;
        _editingLocation = null;
      });
      _resizePanel(AgroMapPanel.minimum(_map.camera.nonRotatedSize.y));
    } else if (choice == 'gps') {
      await _gps();
    }
  }

  void _locationPreferenceChanged() {
    if (!mounted) return;
    if (!DeviceFeatures.instance.isEnabled(DeviceFeature.location)) {
      setState(() => _currentPoint = null);
    }
  }

  String _nearbyDistance(LatLng a, LatLng b) {
    final meters = const Distance()(a, b);
    return meters < 1000
        ? '${meters.round()} m'
        : '${(meters / 1000).toStringAsFixed(1)} km';
  }

  JourneyGpsAccess? _locationIssue;
  void _locationFailure() {
    if (_locationIssue case final issue?) {
      showJourneyLocationNotice(context, issue);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo obtener tu posición. Puedes seleccionar en el mapa.',
          ),
        ),
      );
    }
  }

  Future<LatLng?> _readLocation({bool requestPermission = false}) async {
    _locationIssue = null;
    if (!DeviceFeatures.instance.isEnabled(DeviceFeature.location)) {
      _locationIssue = JourneyGpsAccess.disabledInApp;
      return null;
    }
    if (_locationRequest != null) return _locationRequest;
    _locationRequest = () async {
      try {
        final access = await JourneyLocationSource().access(
          request: requestPermission,
        );
        if (access != JourneyGpsAccess.allowed) {
          _locationIssue = access;
          return null;
        }
        if (_currentPoint != null &&
            _positionAt != null &&
            DateTime.now().difference(_positionAt!) <
                const Duration(minutes: 1)) {
          return _currentPoint;
        }
        final value = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 12),
          ),
        );
        if (!mounted ||
            !DeviceFeatures.instance.isEnabled(DeviceFeature.location)) {
          return null;
        }
        final p = LatLng(value.latitude, value.longitude);
        setState(() {
          _currentPoint = p;
          _positionAt = DateTime.now();
        });
        return p;
      } catch (_) {
        return null;
      }
    }().whenComplete(() => _locationRequest = null);
    return _locationRequest;
  }

  Future<void> _initialLocation() async {
    if (!widget.showTiles) return;
    final p = await _readLocation();
    if (mounted &&
        p != null &&
        _ready &&
        !_userMoved &&
        _model.stops.isEmpty &&
        widget.initialPoint == null) {
      _center(p);
    }
  }

  void _center(LatLng point) {
    if (!_ready) return;
    _cameraAnimation.stop();
    final start = _map.camera.center, zoom = _map.camera.zoom;
    final offset = Offset(
      0,
      -_map.camera.nonRotatedSize.y *
          (_panel.isAttached
              ? _panel.size
              : AgroMapPanel.minimum(_map.camera.nonRotatedSize.y)) /
          2,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _map.move(point, 15, offset: offset);
      return;
    }
    final targetCamera = _map.camera.withPosition(center: point, zoom: 15);
    final target = targetCamera.unproject(
      targetCamera.project(point) - math.Point(offset.dx, offset.dy),
    );
    void tick() {
      if (!mounted || !_ready) return;
      final t = Curves.easeOutCubic.transform(_cameraAnimation.value);
      _map.move(
        LatLng(
          start.latitude + (target.latitude - start.latitude) * t,
          start.longitude + (target.longitude - start.longitude) * t,
        ),
        zoom + (15 - zoom) * t,
      );
    }

    _cameraAnimation.addListener(tick);
    _cameraAnimation
        .forward(from: 0)
        .whenCompleteOrCancel(() => _cameraAnimation.removeListener(tick));
  }

  Future<void> _locate() async {
    if (_reading) return;
    setState(() => _reading = true);
    final p = await _readLocation(requestPermission: true);
    if (!mounted) return;
    setState(() => _reading = false);
    if (p != null) {
      _center(p);
    } else {
      _locationFailure();
    }
  }

  Future<void> _gps() async {
    if (_reading) return;
    setState(() => _reading = true);
    final p = await _readLocation(requestPermission: true);
    if (!mounted) return;
    setState(() => _reading = false);
    if (p == null) {
      _locationFailure();
      return;
    }
    _center(p);
    final stop = await _editStop(JourneyStop(name: 'Mi ubicación', point: p));
    if (mounted && stop != null) {
      _model.add(stop);
      _resizePanel(AgroMapPanel.maximum);
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_model.persistent) {
      await _exit(_model.snapshot());
      return;
    }
    final result = await _model.save(_repository);
    if (mounted && result != null) await _exit(result);
  }

  Future<void> _action(int index, String action) async {
    if (action == 'remove') {
      _model.remove(index);
      return;
    }
    if (action == 'up' || action == 'down') {
      _model.move(index, action == 'up' ? -1 : 1);
      return;
    }
    if (action == 'location') {
      setState(() {
        _choosing = true;
        _editingLocation = index;
      });
      _resizePanel(AgroMapPanel.minimum(_map.camera.nonRotatedSize.y));
      return;
    }
    final stop = await _editStop(_model.stops[index]);
    if (mounted && stop != null) _model.edit(index, stop);
  }

  Future<void> _departure() async {
    final initial = EcuadorClock.wall(_model.departure ?? DateTime.now());
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time != null && mounted) {
      _model.setDeparture(EcuadorClock.instant(date, time.hour, time.minute));
    }
  }

  String? _stopInfo(int i) {
    final c = _model.calculation;
    if (c == null) return null;
    return [
      if (i > 0)
        '${(c.legs[i - 1].distanceMeters / 1000).toStringAsFixed(1)} km · ${journeyDuration(c.legs[i - 1].durationSeconds)} desde ${_model.label(i - 1)}',
      if (_model.departure != null)
        '${i == 0 ? 'Salida' : 'Llegada'}: ${journeyTime(_model.arrivalAt(i))}',
      if ((c.snappedDistancesMeters?[i] ?? 0) > 100)
        'Acceso por vía a ${c.snappedDistancesMeters![i].round()} m; revisa el punto.',
    ].join('\n');
  }

  Future<void> _rename() async {
    if (_model.saving || _model.calculating) return;
    var name = _model.title;
    final form = GlobalKey<FormState>();
    final value = await showJourneyDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Nombre del recorrido'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: name,
            autofocus: true,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nombre'),
            onChanged: (v) => name = v,
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Escribe un nombre.' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(c, name.trim());
            },
            child: const Text('Aplicar'),
          ),
        ],
      ),
    );
    if (value != null && mounted) {
      setState(() {
        _model.title = value;
        _title.text = value;
      });
    }
  }

  Future<void> _saveNamed() async {
    if (_model.saving || _model.calculating || _reading) return;
    if (!_model.persistent && _model.stops.length < 2) return;
    if (_model.title.trim().isEmpty) await _rename();
    if (mounted && _model.title.trim().isNotEmpty) await _save();
  }

  Future<void> _weather() async {
    await pushPageOnce(
      context,
      AgroPageRoute(
        builder: (_) => JourneyWeatherView(
          readStops: () => _model.stops,
          readArrivals: () => [
            for (var i = 0; i < _model.stops.length; i++) _model.arrivalAt(i),
          ],
          changes: _model,
        ),
      ),
    );
  }

  Future<void> _option(String action) async {
    if (_model.saving || _model.calculating || _reading) return;
    switch (action) {
      case 'name':
        await _rename();
      case 'departure':
        await _departure();
      case 'weather':
        await _weather();
      case 'save':
        await _saveNamed();
    }
  }

  Widget _planSummary() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(
          _model.title.trim().isEmpty ? 'Nombre del recorrido' : _model.title,
        ),
        trailing: widget.readOnly ? null : const Icon(Icons.edit_outlined),
        onTap: widget.readOnly || _model.saving || _model.calculating
            ? null
            : _rename,
      ),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          TextButton.icon(
            onPressed: widget.readOnly || _model.saving || _model.calculating
                ? null
                : _departure,
            icon: const Icon(Icons.schedule),
            label: Text(
              _model.departure == null
                  ? 'Hora de salida'
                  : journeyTime(_model.departure),
            ),
          ),
          IconButton(
            tooltip: 'Detalles del clima · Open-Meteo',
            onPressed: _model.saving ? null : _weather,
            icon: const Icon(Icons.cloud_outlined, size: 20),
          ),
        ],
      ),
      if (_model.calculation case final calculation?) ...[
        Text(
          '${(calculation.route.distanceMeters / 1000).toStringAsFixed(1)} km · ${journeyDuration(_model.totalSeconds!)}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(
          'Conducción ${journeyDuration(calculation.route.durationSeconds)} · visitas ${journeyDuration(_model.visitSeconds)}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (_model.departure != null)
          Text(
            'Fin estimado: ${journeyTime(_model.departure!.add(Duration(seconds: _model.totalSeconds!)))}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        Text(
          'Sin tráfico en vivo.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ],
  );

  Widget _footer() {
    if (widget.readOnly) {
      if (widget.onSchedule == null && widget.onStart == null) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.end,
          children: [
            if (widget.onSchedule != null)
              OutlinedButton.icon(
                onPressed: widget.onSchedule,
                icon: const Icon(Icons.event_outlined),
                label: const Text('Programar salida'),
              ),
            if (widget.onStart != null)
              FilledButton.icon(
                onPressed: widget.onStart,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Iniciar recorrido'),
              ),
          ],
        ),
      );
    }
    final calculate = _model.stops.length >= 2 && _model.calculation == null;
    final busy = _model.saving || _model.calculating || _reading;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, bounds) {
              final stacked =
                  bounds.maxWidth < 360 ||
                  MediaQuery.textScalerOf(context).scale(14) > 20;
              final width = stacked
                  ? bounds.maxWidth
                  : (bounds.maxWidth - 8) / 2;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SizedBox(
                    width: width,
                    child: OutlinedButton.icon(
                      onPressed: _model.canAdd && !busy ? _addStop : null,
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(
                        _reading
                            ? 'Cargando…'
                            : _model.canAdd
                            ? (_model.stops.isEmpty
                                  ? 'Elegir origen'
                                  : 'Añadir parada')
                            : '12 puntos',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: FilledButton.icon(
                      onPressed:
                          busy ||
                              (!_model.persistent && _model.stops.length < 2) ||
                              (_model.stops.isEmpty &&
                                  _model.title.trim().isEmpty)
                          ? null
                          : calculate
                          ? () => _model.calculate(_routeRepository)
                          : _saveNamed,
                      icon: Icon(
                        calculate ? Icons.route_outlined : Icons.check,
                      ),
                      label: Text(
                        _model.saving
                            ? 'Guardando…'
                            : _model.calculating
                            ? 'Calculando…'
                            : calculate
                            ? 'Calcular recorrido'
                            : _model.persistent
                            ? (_model.calculation == null
                                  ? 'Guardar borrador'
                                  : 'Guardar calculado')
                            : 'Conservar en sesión',
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          if (!_model.persistent)
            Text(
              'Guardado permanente no disponible.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => JourneyDesign(
    builder: (context) => JourneyWeatherScope(
      readStops: () => _model.stops,
      readArrivals: () => plannedJourneyArrivals(
        _model.stops,
        _model.calculation,
        _model.departure,
      ),
      changes: _model,
      child: _buildJourneyContent(context),
    ),
  );

  Widget _buildJourneyContent(BuildContext context) => PopScope(
    canPop: _leaving,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && !_model.saving) _exit();
    },
    child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AgroPageAppBar(
        neutral: false,
        title: widget.readOnly ? _model.title : 'Crear recorrido',
        actions: [
          if (!widget.readOnly)
            PopupMenuButton<String>(
              tooltip: 'Opciones del recorrido',
              enabled: !_model.saving && !_model.calculating && !_reading,
              onSelected: _option,
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'name',
                  child: Text('Nombre del recorrido'),
                ),
                const PopupMenuItem(
                  value: 'departure',
                  child: Text('Hora de salida'),
                ),
                const PopupMenuItem(
                  value: 'weather',
                  child: Text('Clima por parada'),
                ),
                PopupMenuItem(
                  value: 'save',
                  enabled: _model.persistent || _model.canKeep,
                  child: Text(
                    _model.calculation == null
                        ? 'Guardar borrador'
                        : 'Guardar calculado',
                  ),
                ),
              ],
            ),
        ],
        onBack: () {
          if (!_model.saving) _exit();
        },
      ),
      bottomNavigationBar:
          widget.readOnly && widget.onStart == null && widget.onSchedule == null
          ? null
          : AgroMapDock(child: _footer()),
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
                        widget.initialPoint ??
                        _model.stops.firstOrNull?.point ??
                        const LatLng(-1.67, -78.65),
                    initialZoom: 10,
                    onMapReady: () {
                      if (!mounted) return;
                      setState(() => _ready = true);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        _fit();
                        _initialLocation();
                      });
                    },
                    onPositionChanged: (_, gesture) {
                      if (gesture) {
                        _userMoved = true;
                        _cameraAnimation.stop();
                      }
                    },
                    onTap: (_, point) {
                      if (!_model.saving && !_reading) _selectMapPoint(point);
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
                    if (_model.calculation case final calculation?)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: calculation.route.points,
                            strokeWidth: 4.5,
                            color: AppColors.primary,
                            borderStrokeWidth: 2,
                            borderColor: AppColors.surface,
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        if (_currentPoint case final position?)
                          Marker(
                            point: position,
                            width: 24,
                            height: 24,
                            child: const Icon(
                              Icons.my_location,
                              color: AppColors.info,
                              size: 22,
                            ),
                          ),
                      ],
                    ),
                    JourneyStopsLayer(
                      onSelect: (point) {
                        _userMoved = true;
                        _center(point);
                      },
                      points: _model.stops.map((s) => s.point).toList(),
                      names: _model.stops.map((s) => s.name).toList(),
                    ),
                  ],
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
              AgroPanelControls(
                animation: _panel,
                builder: (context, _) => Positioned(
                  right: 12,
                  bottom:
                      12 +
                      bounds.maxHeight *
                          (_panel.isAttached
                              ? _panel.size
                              : AgroMapPanel.minimum(bounds.maxHeight)),
                  child: Material(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Volver a mi ubicación',
                          onPressed: _reading || _model.saving ? null : _locate,
                          icon: const Icon(Icons.my_location),
                        ),
                        IconButton(
                          tooltip: 'Ver recorrido completo',
                          onPressed: _model.stops.isEmpty
                              ? null
                              : () => _fit(force: true),
                          icon: const Icon(Icons.route_outlined),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              AgroMapPanel(
                controller: _panel,
                initialExtent: 0,
                title: _choosing
                    ? 'Toca el mapa para elegir'
                    : 'Paradas · ${_model.stops.length}/12',
                subtitle: _model.stops.isEmpty
                    ? 'Selecciona el origen para comenzar'
                    : [
                        _model.stops.first.name,
                        if (_model.stops.length > 1) _model.stops.last.name,
                      ].join(' → '),

                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: _planSummary(),
                    ),
                  ),
                  if (_choosing)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.lock_outline,
                              size: 16,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Toca una vía junto al acceso del lugar.',
                              ),
                            ),
                            if (_choosing)
                              IconButton(
                                tooltip: 'Cancelar selección',
                                onPressed: () =>
                                    setState(() => _choosing = false),
                                icon: const Icon(Icons.close),
                              ),
                          ],
                        ),
                      ),
                    ),

                  if (_model.stops.isEmpty)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: JourneyFeedback(
                          'Añade tu origen para empezar.',
                          icon: Icons.add_location_alt_outlined,
                        ),
                      ),
                    ),
                  SliverReorderableList(
                    proxyDecorator: (child, index, animation) => Material(
                      color: AppColors.surface,
                      elevation: 1,
                      borderRadius: BorderRadius.circular(12),
                      child: child,
                    ),
                    itemCount: _model.stops.length,
                    onReorderItem: (oldIndex, newIndex) {
                      if (!widget.readOnly && !_model.saving) {
                        _model.move(oldIndex, newIndex - oldIndex);
                      }
                    },
                    itemBuilder: (context, i) {
                      final stop = _model.stops[i];
                      return JourneyStopTile(
                        key: ValueKey(stop),
                        readOnly: widget.readOnly,
                        stop: stop,
                        extraInfo: _stopInfo(i),
                        weather: JourneyWeatherLine(index: i),
                        index: i,
                        count: _model.stops.length,
                        label: _model.label(i),
                        role: _model.role(i),
                        enabled:
                            !widget.readOnly && !_model.saving && !_reading,
                        onAction: (action) => _action(i, action),
                      );
                    },
                  ),
                  if (_model.error case final error?)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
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
}
