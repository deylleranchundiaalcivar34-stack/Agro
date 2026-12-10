import '../widgets/journey_stop_tile.dart';

import 'package:geolocator/geolocator.dart';

import '../../../../core/behavior/device_features.dart';
import '../../../../core/widgets/permission_notice.dart';
import '../../data/repositories/producer_journeys_repository.dart';
import '../widgets/frequent_point_location.dart';

import 'package:url_launcher/url_launcher.dart';

import '../widgets/journey_stop_editor.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../../core/widgets/agro_ui.dart';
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
  });
  final JourneyDraft? draft;
  final LatLng? initialPoint;
  final bool showTiles;
  final FrequentPointsRepository? pointsRepository;
  final ProducerJourneysRepository? journeysRepository;
  @override
  State<JourneyPlannerView> createState() => _JourneyPlannerViewState();
}

class _JourneyPlannerViewState extends State<JourneyPlannerView> {
  late final _model = JourneyPlannerViewModel(draft: widget.draft);
  late final _repository =
      widget.journeysRepository ?? ProducerJourneysRepository();
  late final _title = TextEditingController(text: _model.title);
  final _map = MapController();
  final _panel = DraggableScrollableController();
  bool _ready = false, _choosing = false, _leaving = false, _reading = false;
  int? _editingLocation;
  String? _fittedLocations;
  @override
  void initState() {
    super.initState();
    _model.addListener(_changed);
    _model.checkPersistence(_repository);
  }

  void _changed() {
    if (mounted) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fit();
      });
    }
  }

  void _fit() {
    if (!_ready || _model.stops.isEmpty) return;
    final locations =
        _model.stops
            .map((s) => '${s.point.latitude},${s.point.longitude}')
            .toSet()
            .toList()
          ..sort();
    final signature = locations.join(';');
    if (_fittedLocations == signature) return;
    _fittedLocations = signature;
    if (_model.stops.length == 1) {
      _map.move(
        _model.stops.first.point,
        14,
        offset: Offset(
          0,
          -_map.camera.nonRotatedSize.y *
              (_panel.isAttached ? _panel.size : .52) /
              2,
        ),
      );
      return;
    }
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(
          _model.stops.map((s) => s.point).toList(),
        ),
        padding: EdgeInsets.fromLTRB(
          48,
          80,
          48,
          _map.camera.nonRotatedSize.y *
                  (_panel.isAttached ? _panel.size : .52) +
              16,
        ),
        maxZoom: 16,
      ),
    );
  }

  @override
  void dispose() {
    _model.removeListener(_changed);
    _model.dispose();
    _title.dispose();
    _map.dispose();
    _panel.dispose();
    super.dispose();
  }

  Future<void> _exit([JourneyDraft? result]) async {
    if (result == null &&
        (_model.stops.isNotEmpty || _title.text.trim().isNotEmpty)) {
      final discard = await showDialog<bool>(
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
      _model.edit(index, _model.stops[index].copyWith(point: point));
      _resizePanel(.52);
      return;
    }
    final stop = await _editStop(JourneyStop(name: '', point: point));
    if (mounted && stop != null) {
      _model.add(stop);
      _resizePanel(.52);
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

  Future<JourneyStop?> _editStop(JourneyStop stop) => showDialog<JourneyStop>(
    context: context,
    builder: (_) => JourneyStopEditor(stop: stop),
  );

  Future<void> _frequent() async {
    if (_reading) return;
    setState(() => _reading = true);
    try {
      final points =
          await (widget.pointsRepository ?? FrequentPointsRepository())
              .listMine()
              .timeout(const Duration(seconds: 12));
      if (!mounted) return;
      final selected = await showModalBottomSheet<int>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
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
      builder: (c) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: Text('Añadir parada')),
          for (final option in [
            ('frequent', Icons.bookmark_outline, 'Punto frecuente'),
            ('map', Icons.add_location_alt_outlined, 'Seleccionar en el mapa'),
            ('gps', Icons.my_location, 'Usar mi ubicación actual'),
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
      _resizePanel(.28);
    } else if (choice == 'gps') {
      await _gps();
    }
  }

  Future<void> _gps() async {
    if (_reading) return;
    final features = DeviceFeatures.instance;
    if (!features.isEnabled(DeviceFeature.location)) {
      showPermissionNotice(context, 'Activa Ubicación para usar tu posición.');
      return;
    }
    setState(() => _reading = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('GPS apagado');
      }
      var permission = await Geolocator.checkPermission();
      if (!mounted) return;
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted) return;
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        showPermissionNotice(context, 'Permite el acceso a tu ubicación.');
        return;
      }
      if (!features.isEnabled(DeviceFeature.location)) return;
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (!mounted || !features.isEnabled(DeviceFeature.location)) return;
      final stop = await _editStop(
        JourneyStop(
          name: 'Mi ubicación',
          point: LatLng(position.latitude, position.longitude),
        ),
      );
      if (mounted && stop != null) {
        _model.add(stop);
        _resizePanel(.52);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo obtener tu ubicación. Puedes elegirla en el mapa.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _reading = false);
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
      _resizePanel(.28);
      return;
    }
    final stop = await _editStop(_model.stops[index]);
    if (mounted && stop != null) _model.edit(index, stop);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _leaving,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && !_model.saving) _exit();
    },
    child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AgroPageAppBar(
        title: 'Crear recorrido',
        onBack: () {
          if (!_model.saving) _exit();
        },
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Material(
          color: AppColors.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_model.error case final error?)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: _model.canAdd && !_reading && !_model.saving
                      ? _addStop
                      : null,
                  icon: const Icon(Icons.add),
                  label: Text(
                    _reading
                        ? 'Obteniendo ubicación o puntos…'
                        : _model.canAdd
                        ? 'Añadir parada'
                        : 'Límite de 12 puntos',
                  ),
                ),
                const SizedBox(height: 4),
                FilledButton(
                  onPressed:
                      !_model.saving &&
                          (_model.persistent
                              ? _model.title.trim().isNotEmpty
                              : _model.canKeep)
                      ? _save
                      : null,
                  child: Text(
                    _model.saving
                        ? 'Guardando…'
                        : _model.persistent
                        ? 'Guardar borrador'
                        : 'Conservar en esta sesión',
                  ),
                ),
                if (!_model.persistent)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Guardado permanente pendiente de habilitación.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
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
                        widget.initialPoint ??
                        _model.stops.firstOrNull?.point ??
                        const LatLng(-1.67, -78.65),
                    initialZoom: 10,
                    onMapReady: () {
                      _ready = true;
                      _fit();
                    },
                    onTap: (_, point) {
                      if (!_model.saving && !_reading) _selectMapPoint(point);
                    },
                  ),
                  children: [
                    if (widget.showTiles)
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.agro.app.proyecto_agro',
                        tileDisplay: const TileDisplay.instantaneous(),
                      ),
                    MarkerLayer(
                      markers: [
                        for (var i = 0; i < _model.stops.length; i++)
                          Marker(
                            point: _model.stops[i].point,
                            width: 44,
                            height: 44,
                            child: Semantics(
                              label:
                                  '${_model.label(i)}: ${_model.stops[i].name}',
                              child: CircleAvatar(
                                backgroundColor: AppColors.surface,
                                child: CircleAvatar(
                                  radius: 18,
                                  backgroundColor: AppColors.primary,
                                  child: Text(
                                    _model.label(i),
                                    style: const TextStyle(
                                      color: AppColors.surface,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 64, right: 12),
                        child: TextButton(
                          onPressed: () => launchUrl(
                            Uri.parse(
                              'https://www.openstreetmap.org/copyright',
                            ),
                          ),
                          style: TextButton.styleFrom(
                            backgroundColor: AppColors.surface,
                            minimumSize: const Size(48, 48),
                          ),
                          child: const Text('© OpenStreetMap'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 12,
                left: 16,
                right: 16,
                child: AgroPanel(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.lock_outline,
                        size: 18,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _choosing
                              ? 'Toca el mapa para elegir la ubicación'
                              : 'Plan privado · sin ruta calculada',
                        ),
                      ),
                      if (_choosing)
                        IconButton(
                          tooltip: 'Cancelar selección',
                          onPressed: () => setState(() => _choosing = false),
                          icon: const Icon(Icons.close),
                        ),
                    ],
                  ),
                ),
              ),
              DraggableScrollableSheet(
                controller: _panel,
                initialChildSize: _choosing ? .25 : .52,
                minChildSize: .25,
                maxChildSize: .88,
                builder: (context, scroll) => Material(
                  color: AppColors.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.textHint,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      Expanded(
                        child: CustomScrollView(
                          controller: scroll,
                          slivers: [
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  16,
                                  16,
                                  8,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    TextFormField(
                                      controller: _title,
                                      maxLength: 120,
                                      enabled: !_model.saving,
                                      decoration: const InputDecoration(
                                        labelText: 'Nombre del recorrido',
                                      ),
                                      onChanged: (v) =>
                                          setState(() => _model.title = v),
                                    ),
                                    Text(
                                      'Orden de las paradas · ${_model.stops.length}/${JourneyPlannerViewModel.maxStops}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'Arrastra el indicador o utiliza el menú para mover una parada.',
                                    ),
                                    if (_model.stops.isEmpty)
                                      const Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: 24,
                                        ),
                                        child: Text(
                                          'Empieza por el origen. La última ubicación será el destino.',
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            SliverReorderableList(
                              itemCount: _model.stops.length,
                              onReorderItem: (oldIndex, newIndex) {
                                if (!_model.saving) {
                                  _model.move(oldIndex, newIndex - oldIndex);
                                }
                              },
                              itemBuilder: (context, i) {
                                final stop = _model.stops[i];
                                return JourneyStopTile(
                                  key: ValueKey(stop),
                                  stop: stop,
                                  index: i,
                                  count: _model.stops.length,
                                  label: _model.label(i),
                                  role: _model.role(i),
                                  enabled: !_model.saving && !_reading,
                                  onAction: (action) => _action(i, action),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
