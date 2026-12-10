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
  });
  final JourneyDraft? draft;
  final LatLng? initialPoint;
  final bool showTiles;
  final FrequentPointsRepository? pointsRepository;
  @override
  State<JourneyPlannerView> createState() => _JourneyPlannerViewState();
}

class _JourneyPlannerViewState extends State<JourneyPlannerView> {
  late final _model = JourneyPlannerViewModel(draft: widget.draft);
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
      _map.move(_model.stops.first.point, 14);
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
          MediaQuery.sizeOf(context).height * .52,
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
            'Este plan todavía no se ha conservado en esta sesión.',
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
                  leading: const Icon(Icons.bookmark_outline),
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
      if (!didPop) _exit();
    },
    child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AgroPageAppBar(title: 'Crear recorrido', onBack: () => _exit()),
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
                    onTap: (_, point) => _selectMapPoint(point),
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
                              onReorderItem: (oldIndex, newIndex) =>
                                  _model.move(oldIndex, newIndex - oldIndex),
                              itemBuilder: (context, i) {
                                final stop = _model.stops[i];
                                return ListTile(
                                  key: ValueKey(stop),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  leading: ReorderableDelayedDragStartListener(
                                    index: i,
                                    child: Semantics(
                                      label:
                                          'Arrastrar parada ${_model.label(i)}',
                                      child: SizedBox.square(
                                        dimension: 48,
                                        child: Center(
                                          child: CircleAvatar(
                                            radius: 17,
                                            backgroundColor: AppColors.primary,
                                            child: Text(
                                              _model.label(i),
                                              style: const TextStyle(
                                                color: AppColors.surface,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  title: Text(stop.name),
                                  subtitle: Text(
                                    '${_model.role(i)} · ${stop.visitMinutes} min de visita',
                                  ),
                                  trailing: PopupMenuButton<String>(
                                    tooltip:
                                        'Opciones de parada ${_model.label(i)}',
                                    onSelected: (a) => _action(i, a),
                                    itemBuilder: (_) => [
                                      const PopupMenuItem(
                                        value: 'edit',
                                        child: Text('Editar nombre y duración'),
                                      ),
                                      const PopupMenuItem(
                                        value: 'location',
                                        child: Text(
                                          'Cambiar ubicación en mapa',
                                        ),
                                      ),
                                      if (i > 0)
                                        const PopupMenuItem(
                                          value: 'up',
                                          child: Text('Mover arriba'),
                                        ),
                                      if (i < _model.stops.length - 1)
                                        const PopupMenuItem(
                                          value: 'down',
                                          child: Text('Mover abajo'),
                                        ),
                                      const PopupMenuItem(
                                        value: 'remove',
                                        child: Text('Eliminar parada'),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: _model.canAdd && !_reading
                                          ? _frequent
                                          : null,
                                      icon: const Icon(
                                        Icons.bookmark_add_outlined,
                                      ),
                                      label: Text(
                                        _reading
                                            ? 'Cargando puntos…'
                                            : 'Punto frecuente',
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _model.canAdd
                                          ? () {
                                              setState(() {
                                                _choosing = true;
                                                _editingLocation = null;
                                              });
                                              _resizePanel(.28);
                                            }
                                          : null,
                                      icon: const Icon(
                                        Icons.add_location_alt_outlined,
                                      ),
                                      label: const Text('Elegir en mapa'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Borrador de sesión: no se sincroniza. Cálculo y programación pendientes.',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: AppColors.textSecondary),
                            ),
                            const SizedBox(height: 8),
                            FilledButton(
                              onPressed: _model.canKeep
                                  ? () => _exit(_model.snapshot())
                                  : null,
                              child: const Text('Conservar en esta sesión'),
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
