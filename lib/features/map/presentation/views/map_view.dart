import '../widgets/agro_map_tiles.dart';
import '../../../../core/widgets/agro_feedback.dart';
import '../../../producer_routes/presentation/widgets/journey_design.dart';
import '../../../../core/router/navigation.dart';

import 'dart:async';

import '../widgets/agro_map_panel.dart';
import '../widgets/map_attribution.dart';
import '../widgets/osm_tile_provider.dart';
import '../../../producer_routes/presentation/views/shared_journeys_view.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';

import '../../../../core/behavior/device_permissions.dart';

import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../../../core/behavior/device_features.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/analytics/usage_analytics.dart';
import '../../../../core/constants/app_durations.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../../core/widgets/agro_brand_loading.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../../core/widgets/permission_notice.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../chat/presentation/widgets/contact_producer_button.dart';
import '../../data/models/ecuador_administrative_catalog.dart';
import '../../../products/data/repositories/products_repository.dart';
import '../../../main/presentation/views/main_navigation_view.dart';
import '../../data/repositories/public_location_repository.dart';
import '../../data/models/route_preview.dart';
import '../../data/repositories/route_preview_repository.dart';
import '../widgets/map_filters_sheet.dart';
import '../../data/models/producer_map_entry.dart';
import '../viewmodels/map_producers_viewmodel.dart';
export '../../data/models/producer_map_entry.dart';
import '../widgets/map_route_panel.dart';

/// Agrupa productores cercanos para su representacion en el mapa.
class ProducerMapCluster {
  const ProducerMapCluster({required this.entries, required this.point});

  final List<ProducerMapEntry> entries;
  final LatLng point;

  bool get isCluster => entries.length > 1;

  static List<ProducerMapCluster> group(
    List<ProducerMapEntry> entries,
    MapCamera? camera,
  ) {
    if (camera == null || entries.length < 2) {
      return entries
          .map(
            (entry) => ProducerMapCluster(
              entries: [entry],
              point: LatLng(entry.location.latitude, entry.location.longitude),
            ),
          )
          .toList(growable: false);
    }

    const radius = 52.0;
    const cellSize = 52.0;
    final projected = entries
        .map(
          (entry) => camera.project(
            LatLng(entry.location.latitude, entry.location.longitude),
          ),
        )
        .toList(growable: false);
    final parents = List<int>.generate(entries.length, (index) => index);

    int rootOf(int index) {
      var root = index;
      while (parents[root] != root) {
        root = parents[root];
      }
      while (parents[index] != index) {
        final parent = parents[index];
        parents[index] = root;
        index = parent;
      }
      return root;
    }

    void join(int first, int second) {
      final firstRoot = rootOf(first);
      final secondRoot = rootOf(second);
      if (firstRoot != secondRoot) parents[secondRoot] = firstRoot;
    }

    final cells = <(int, int), List<int>>{};
    for (var index = 0; index < projected.length; index++) {
      final point = projected[index];
      final cellX = (point.x / cellSize).floor();
      final cellY = (point.y / cellSize).floor();
      for (var dx = -1; dx <= 1; dx++) {
        for (var dy = -1; dy <= 1; dy++) {
          for (final neighbor in cells[(cellX + dx, cellY + dy)] ?? const []) {
            final other = projected[neighbor];
            final differenceX = point.x - other.x;
            final differenceY = point.y - other.y;
            if (differenceX * differenceX + differenceY * differenceY <=
                radius * radius) {
              join(index, neighbor);
            }
          }
        }
      }
      (cells[(cellX, cellY)] ??= []).add(index);
    }

    final grouped = <int, List<ProducerMapEntry>>{};
    for (var index = 0; index < entries.length; index++) {
      (grouped[rootOf(index)] ??= []).add(entries[index]);
    }
    return grouped.values
        .map((group) {
          if (group.length == 1) {
            final location = group.single.location;
            return ProducerMapCluster(
              entries: group,
              point: LatLng(location.latitude, location.longitude),
            );
          }
          final latitude =
              group
                  .map((entry) => entry.location.latitude)
                  .reduce((a, b) => a + b) /
              group.length;
          final longitude =
              group
                  .map((entry) => entry.location.longitude)
                  .reduce((a, b) => a + b) /
              group.length;
          return ProducerMapCluster(
            entries: group,
            point: LatLng(
              (latitude * 100).roundToDouble() / 100,
              (longitude * 100).roundToDouble() / 100,
            ),
          );
        })
        .toList(growable: false);
  }
}

/// Presenta el mapa y las ubicaciones publicas disponibles.
class MapView extends StatefulWidget {
  const MapView({
    super.key,
    this.locationRepository,
    this.productsRepository,
    this.createTileProvider,
    this.showTiles = true,
    this.preview = false,
  });
  final PublicLocationRepository? locationRepository;
  final ProductsRepository? productsRepository;
  final TileProvider Function()? createTileProvider;
  final bool showTiles;
  final bool preview;

  @override
  State<MapView> createState() => _MapViewState();
}

enum _MapTiles { loading, ready, failed }

/// Coordina la carga, filtros e interacciones del mapa.
class _MapViewState extends State<MapView> with WidgetsBindingObserver {
  static const _positionSettings = LocationSettings(
    accuracy: LocationAccuracy.high,
    timeLimit: Duration(seconds: 12),
  );

  final _mapPanel = DraggableScrollableController();
  bool _routesTab = false;
  static const _sheetShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  );

  static AnimationStyle _sheetMotion(BuildContext context) => AnimationStyle(
    duration: AppDurations.resolve(context, const Duration(milliseconds: 200)),
    reverseDuration: AppDurations.resolve(
      context,
      const Duration(milliseconds: 150),
    ),
  );

  ModuleRefreshRegistry? _refreshRegistry;
  final _service = SupabaseService();
  late final _locations =
      widget.locationRepository ??
      PublicLocationRepository(supabaseService: _service);
  late final _products =
      widget.productsRepository ??
      ProductsRepository(supabaseService: _service);
  late final Future<List<EcuadorProvince>> _catalogFuture =
      EcuadorAdministrativeCatalog.load();
  final _controller = MapController();
  late TileProvider _tileProvider = _createTileProvider();
  int _tileAttempt = 0;
  final _visibleTiles = <TileCoordinates, TileImage>{};
  late _MapTiles _tiles = widget.showTiles
      ? _MapTiles.loading
      : _MapTiles.ready;
  MapCamera? _tileCamera;
  Timer? _tileTimeout, _freshnessTimer;
  bool _tileCheckScheduled = false;
  final _routes = RoutePreviewRepository();
  final _searchController = TextEditingController();
  MapCamera? _mapCamera;
  Object? _surfaceKey;
  Widget? _mapSurface;
  bool _userMovedMap = false;
  String? _selectedProducer;
  bool _producerSheetOpen = false;
  int _clusterZoomLevel = 8;
  late final _producerData = MapProducersViewModel(
    locations: _locations,
    products: _products,
  );
  List<ProducerMapEntry> get _entries => _producerData.entries;
  final _baseWatch = Stopwatch();
  LatLng? _position;
  bool _mapIsActive = false;
  bool _locationAllowed = false;
  late bool _useLocation;
  final _features = DeviceFeatures.instance;
  bool _locating = false;
  RoutePreview? _activeRoute;
  String? _routeDestination;
  bool _routeLoading = false;
  MapFilters _filters = defaultMapFilters;
  bool get _loading => _producerData.loading;
  String? get _error => _producerData.error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _producerData.addListener(_producersChanged);
    _freshnessTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted &&
          _mapIsActive &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_load());
      }
    });
    _baseWatch.start();
    _useLocation =
        !widget.preview && _features.isEnabled(DeviceFeature.location);
    if (!widget.preview) _features.addListener(_deviceFeaturesChanged);
    if (widget.showTiles) _startTileTimeout();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (active && !_mapIsActive && _mapCamera != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _mapIsActive) unawaited(_refreshNearby());
      });
    }
    if (active && !_mapIsActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _mapIsActive) unawaited(_load());
      });
    }
    _mapIsActive = active;
    final registry = ModuleRefreshScope.maybeOf(context);
    if (identical(registry, _refreshRegistry)) return;
    _refreshRegistry?.unregister(AppRoutes.map);
    _refreshRegistry = registry;
    _refreshRegistry?.register(AppRoutes.map, _refresh);
  }

  Future<void> _refresh() {
    if (_tiles == _MapTiles.failed) _retryTiles();
    return _load(force: true);
  }

  TileProvider _createTileProvider() =>
      widget.createTileProvider?.call() ?? OsmTileProvider();

  void _producersChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load({bool force = false}) => _producerData.load(force: force);

  void _retryTiles() {
    setState(() {
      _tiles = _MapTiles.loading;
      _tileAttempt++;
      _tileProvider = _createTileProvider();
    });
    _baseWatch.reset();
    _baseWatch.start();
    _startTileTimeout();
  }

  void _startTileTimeout() {
    _visibleTiles.clear();
    _tileCamera = null;
    _tileTimeout?.cancel();
    _tileTimeout = Timer(const Duration(seconds: 12), () {
      if (mounted && _tiles == _MapTiles.loading) {
        _finishTileLoad(_MapTiles.failed);
      }
    });
  }

  Widget _observeTile(BuildContext context, Widget child, TileImage tile) {
    if (_tiles != _MapTiles.loading) return child;
    // Before the map is revealed, only layout changes can change the camera.
    // TileLayer renders every tile in that viewport, even before it has an image.
    final camera = MapCamera.of(context);
    if (_tileCamera != camera) {
      _tileCamera = camera;
      _visibleTiles.clear();
    }
    _visibleTiles[tile.coordinates] = tile;
    _scheduleTileCheck();
    return child;
  }

  void _scheduleTileCheck() {
    if (_tileCheckScheduled || _tiles != _MapTiles.loading) return;
    _tileCheckScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _tileCheckScheduled = false;
      if (!mounted || _tiles != _MapTiles.loading || _visibleTiles.isEmpty) {
        return;
      }
      if (_visibleTiles.values.any((tile) => tile.loadError)) {
        _finishTileLoad(_MapTiles.failed);
      } else if (_visibleTiles.values.every((tile) => tile.readyToDisplay)) {
        _finishTileLoad(_MapTiles.ready);
      }
    });
    binding.ensureVisualUpdate();
  }

  void _finishTileLoad(_MapTiles result) {
    _tileTimeout?.cancel();
    _visibleTiles.clear();
    _tileCamera = null;
    setState(() => _tiles = result);
    if (result == _MapTiles.ready) {
      assert(() {
        debugPrint(
          '[Mapa] mosaicos iniciales listos: ${_baseWatch.elapsedMilliseconds} ms',
        );
        return true;
      }());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _mapIsActive &&
        _mapCamera != null) {
      unawaited(_refreshNearby());
    }
  }

  void _deviceFeaturesChanged() {
    final enabled = _features.isEnabled(DeviceFeature.location);
    if (_useLocation == enabled) return;
    _useLocation = enabled;
    if (!enabled) {
      _setLocationAvailability(false);
    } else if (_mapIsActive && _mapCamera != null) {
      unawaited(_refreshNearby());
    }
  }

  void _setLocationAvailability(bool allowed) {
    if (_locationAllowed == allowed && (allowed || _position == null)) return;
    setState(() {
      _locationAllowed = allowed;
      if (!allowed) {
        _position = null;
        _activeRoute = null;
        _routeDestination = null;
      }
    });
  }

  Future<void> _refreshNearby({bool userRequested = false}) async {
    if (widget.preview) return;
    if (!_useLocation) {
      if (userRequested) {
        showPermissionNotice(
          context,
          'Activa Ubicación para buscar productores cerca de ti.',
        );
      }
      return;
    }
    if (_locating) return;
    _locating = true;
    try {
      final permission = await DevicePermissions.location(
        request: userRequested,
      );
      final allowed =
          permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;
      if (!mounted || !_mapIsActive || !_useLocation) return;
      _setLocationAvailability(allowed);
      if (!allowed) {
        if (userRequested) {
          showPermissionNotice(
            context,
            'Permite la ubicación del teléfono para buscar cerca de ti.',
            actionLabel: 'Abrir ajustes',
            onAction: Geolocator.openAppSettings,
          );
        }
        return;
      }
      if (_position != null) {
        if (userRequested) _moveAbovePanel(_position!, 12);
        return;
      }
      if (_routeLoading) return;
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (userRequested) {
          _notice(
            'Activa la ubicación del teléfono para buscar cerca de ti.',
            actionLabel: 'Activar',
            onAction: Geolocator.openLocationSettings,
          );
        }
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: _positionSettings,
      );
      if (!mounted ||
          !_mapIsActive ||
          !_useLocation ||
          _position != null ||
          _routeLoading) {
        return;
      }
      final point = LatLng(position.latitude, position.longitude);
      setState(() => _position = point);
      if (userRequested || !_userMovedMap) _moveAbovePanel(point, 12);
    } catch (_) {
      if (userRequested) _notice('No se pudo obtener tu ubicación.');
    } finally {
      _locating = false;
    }
  }

  Future<void> _traceRoute(ProducerMapEntry entry) async {
    if (widget.preview || _routeLoading) return;
    if (!_useLocation) {
      showPermissionNotice(context, 'Activa Ubicación para calcular la ruta.');
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.route_outlined),
        title: const Text('Calcular ruta al productor'),
        content: const Text(
          'Para estimar el recorrido, se enviará tu ubicación actual y la zona '
          'pública aproximada del productor a OpenRouteService. No guardaremos '
          'tu ubicación. El tiempo es estimado y no incluye tráfico en vivo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.route),
            label: const Text('Compartir y calcular'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted || !_useLocation) return;

    setState(() => _routeLoading = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception(
          'Activa la ubicación del dispositivo para calcular la ruta.',
        );
      }
      final permission = await DevicePermissions.location(request: true);
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        if (mounted) {
          setState(() => _routeLoading = false);
          showPermissionNotice(
            context,
            'Permite la ubicación del teléfono para calcular la ruta.',
            actionLabel: 'Abrir ajustes',
            onAction: Geolocator.openAppSettings,
          );
        }
        return;
      }
      final currentPosition = await Geolocator.getCurrentPosition(
        locationSettings: _positionSettings,
      );
      if (!mounted) return;
      if (!_useLocation) {
        setState(() => _routeLoading = false);
        return;
      }
      final origin = LatLng(
        currentPosition.latitude,
        currentPosition.longitude,
      );
      final route = await _routes.calculate(
        originLatitude: origin.latitude,
        originLongitude: origin.longitude,
        destinationLatitude: entry.location.latitude,
        destinationLongitude: entry.location.longitude,
      );
      if (!mounted) return;
      if (!_useLocation) {
        setState(() => _routeLoading = false);
        return;
      }
      setState(() {
        _position = origin;
        _activeRoute = route;
        _routeDestination = entry.location.alias;
        _routeLoading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _activeRoute != route || route.points.isEmpty) return;
        final viewport = _controller.camera.nonRotatedSize;
        final panelHeight =
            viewport.y *
            (_mapPanel.isAttached
                ? _mapPanel.size
                : AgroMapPanel.minimum(viewport.y));
        final sides = math.min(48.0, viewport.x * .15);
        _controller.fitCamera(
          CameraFit.coordinates(
            coordinates: route.points,
            padding: EdgeInsets.fromLTRB(
              sides,
              math.min(112.0, viewport.y * .24),
              sides,
              math.min(panelHeight + 56, viewport.y * .6),
            ),
            maxZoom: 15,
          ),
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _routeLoading = false);
      final message = error is TimeoutException
          ? 'No se pudo obtener tu ubicación para calcular la ruta.'
          : error.toString().replaceFirst('Exception: ', '');
      _notice(message);
    }
  }

  void _closeRoute() {
    setState(() {
      _activeRoute = null;
      _routeDestination = null;
      _routeLoading = false;
    });
  }

  void _notice(String message, {String? actionLabel, VoidCallback? onAction}) {
    if (mounted) {
      ScaffoldMessenger.of(context).showAgroSnackBar(
        SnackBar(
          content: Text(message),
          action: actionLabel == null || onAction == null
              ? null
              : SnackBarAction(label: actionLabel, onPressed: onAction),
        ),
      );
    }
  }

  double _distanceKm(LatLng target) =>
      const Distance().as(LengthUnit.Kilometer, _position!, target);

  List<String> get _categories =>
      _entries
          .expand(
            (entry) => entry.products.map((product) => product.categoryName),
          )
          .toSet()
          .toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  Iterable<ProducerMapEntry> _matchingProducers(MapFilters filters) {
    final radiusEntries = ProducerMapEntry.withinRadius(
      _entries,
      _position,
      filters.radiusKm,
    );
    final areaEntries = radiusEntries.where((entry) {
      final provinceMatches =
          filters.province == null ||
          entry.location.province == filters.province;
      final cantonMatches =
          filters.canton == null || entry.location.canton == filters.canton;
      return provinceMatches && cantonMatches;
    });
    final query = _query.trim().toLowerCase();
    return areaEntries
        .map((entry) {
          final producerMatches =
              entry.location.alias.toLowerCase().contains(query) ||
              entry.location.placeName.toLowerCase().contains(query);
          final products = entry.products.where((product) {
            final matchesCategory =
                filters.category == null ||
                product.categoryName == filters.category;
            final matchesQuery =
                query.isEmpty ||
                producerMatches ||
                product.name.toLowerCase().contains(query) ||
                product.categoryName.toLowerCase().contains(query);
            return matchesCategory && matchesQuery;
          }).toList();
          return ProducerMapEntry(entry.location, products);
        })
        .where((entry) => entry.products.isNotEmpty);
  }

  List<ProducerMapEntry> get _visible {
    final results = _matchingProducers(_filters).toList();
    if (_position != null) {
      results.sort(
        (first, second) =>
            _distanceKm(
              LatLng(first.location.latitude, first.location.longitude),
            ).compareTo(
              _distanceKm(
                LatLng(second.location.latitude, second.location.longitude),
              ),
            ),
      );
    }
    return results;
  }

  void _showProducer(ProducerMapEntry entry) {
    if (_producerSheetOpen) {
      return;
    }
    setState(() {
      _producerSheetOpen = true;
      _selectedProducer = entry.location.producerId;
    });
    final mapContext = context;
    final point = LatLng(entry.location.latitude, entry.location.longitude);
    final auth = context.read<AuthViewModel>();
    final userId = auth.currentUser?.id;
    final canInteract =
        !widget.preview &&
        (auth.selectedRole == UserRole.buyer ||
            auth.selectedRole == UserRole.producer) &&
        entry.location.producerId != userId;
    final contactProduct = entry.products
        .where((product) => product.producerId != userId)
        .firstOrNull;
    final detailPanel = DraggableScrollableController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      enableDrag: false,
      elevation: 0,
      shape: _sheetShape,
      sheetAnimationStyle: _sheetMotion(context),
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SizedBox(
        height:
            MediaQuery.sizeOf(sheetContext).height -
            MediaQuery.paddingOf(sheetContext).top,
        child: Stack(children: [
          Positioned.fill(child: Semantics(
            label: 'Cerrar información del productor', button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.pop(sheetContext),
              child: const SizedBox.expand(),
            ),
          )),
          AgroMapPanel(
          controller: detailPanel,
          initialExtent: AgroMapPanel.maximum,
          title: entry.location.alias,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              sliver: SliverList.list(
                children: [
                  AgroPanel(
                    color: AppColors.primarySurface,
                    child: Row(
                      children: [
                        const CircleAvatar(
                          backgroundColor: AppColors.surface,
                          foregroundColor: AppColors.primaryDark,
                          child: Icon(Icons.agriculture_outlined),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.location.alias,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 4),
                              Text(entry.location.placeName),
                              if (_position != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'A ${_distanceKm(point).toStringAsFixed(1).replaceFirst('.', ',')} km de ti',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: AppColors.primaryDark),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Cerrar información',
                          onPressed: () => Navigator.pop(sheetContext),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  if (canInteract) ...[
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _routeLoading
                          ? null
                          : () {
                              Navigator.pop(sheetContext);
                              _traceRoute(entry);
                            },
                      icon: const Icon(Icons.directions),
                      label: const Text('Ver ruta y tiempo estimado'),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Text(
                    'Productos disponibles',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  ...entry.products.map(
                    (product) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AgroPanel(
                        color: AppColors.background,
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                          ),
                          leading: const Icon(
                            Icons.eco_outlined,
                            color: AppColors.primary,
                          ),
                          title: Text(product.name),
                          subtitle: Text(
                            '${product.categoryName} · ${product.phaseName}',
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                product.priceWithUnit,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Icon(Icons.chevron_right, size: 18),
                            ],
                          ),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            mapContext.push(
                              widget.preview
                                  ? AppRoutes.adminPreviewProduct(product.id)
                                  : '${AppRoutes.products}/${product.id}',
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (!widget.preview)
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!mounted) return;
                          mapContext.pushOnce(
                            AppRoutes.publicProducerProfile.replaceFirst(
                              ':producerId',
                              entry.location.producerId,
                            ),
                          );
                        });
                      },
                      icon: const Icon(Icons.person_outline),
                      label: const Text('Ver perfil del productor'),
                    ),
                  if (canInteract &&
                      userId != null &&
                      contactProduct != null) ...[
                    const SizedBox(height: 12),
                    ContactProducerButton(
                      account: userId,
                      productId: contactProduct.id,
                      product: contactProduct,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        ]),
      ),
    ).whenComplete(() {
      detailPanel.dispose();
      if (mounted) {
        setState(() {
          _producerSheetOpen = false;
          _selectedProducer = null;
        });
      }
    });
  }

  void _showProducerCluster(ProducerMapCluster cluster) {
    final clusterPanel = DraggableScrollableController();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      showDragHandle: false,
      elevation: 0,
      shape: _sheetShape,
      sheetAnimationStyle: _sheetMotion(context),
      builder: (sheetContext) => SizedBox(
        height:
            MediaQuery.sizeOf(sheetContext).height -
            MediaQuery.paddingOf(sheetContext).top,
        child: AgroMapPanel(
          controller: clusterPanel,
          title: 'Productores',
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              sliver: SliverList.separated(
                itemCount: cluster.entries.length + 1,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '${cluster.entries.length} productores en esta zona',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    );
                  }
                  final entry = cluster.entries[index - 1];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: AppColors.primarySurface,
                      child: Icon(Icons.agriculture, color: AppColors.primary),
                    ),
                    title: Text(entry.location.alias),
                    subtitle: Text(
                      '${entry.location.placeName} · ${entry.products.length} '
                      '${entry.products.length == 1 ? 'producto' : 'productos'}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _showProducer(entry);
                      });
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ).whenComplete(clusterPanel.dispose);
  }

  List<Marker> _producerMarkers(
    List<ProducerMapEntry> entries,
  ) => ProducerMapCluster.group(entries, _mapCamera)
      .map((cluster) {
        if (!cluster.isCluster) {
          final entry = cluster.entries.single;
          final selected = entry.location.producerId == _selectedProducer;
          return Marker(
            point: cluster.point,
            width: 48,
            height: 48,
            child: Tooltip(
              message:
                  '${entry.location.alias} · ${entry.products.length} productos',
              child: Material(
                color: selected ? AppColors.primaryDark : AppColors.surface,
                shape: CircleBorder(
                  side: BorderSide(
                    color: selected ? AppColors.surface : AppColors.primary,
                    width: 2,
                  ),
                ),
                elevation: 1,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => _showProducer(entry),
                  child: Center(
                    child: CircleAvatar(
                      radius: 17,
                      backgroundColor: selected
                          ? AppColors.primaryDark
                          : AppColors.primarySurface,
                      foregroundColor: selected
                          ? AppColors.surface
                          : AppColors.primaryDark,
                      child: const Icon(Icons.agriculture, size: 22),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        return Marker(
          point: cluster.point,
          width: 52,
          height: 52,
          child: Tooltip(
            message: '${cluster.entries.length} productores en esta zona',
            child: Material(
              color: AppColors.primaryDark,
              shape: const CircleBorder(
                side: BorderSide(color: AppColors.surface, width: 3),
              ),
              elevation: 1,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => _showProducerCluster(cluster),
                child: Center(
                  child: Text(
                    '${cluster.entries.length}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppColors.surface,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      })
      .toList(growable: false);

  Future<void> _showFilters() async {
    FocusScope.of(context).unfocus();
    final selected = await showModalBottomSheet<MapFilters>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      elevation: 0,
      backgroundColor: AppColors.surface,
      shape: _sheetShape,
      sheetAnimationStyle: _sheetMotion(context),
      builder: (_) => MapFiltersSheet(
        initial: _filters,
        provinces: _catalogFuture,
        categories: _categories,
        hasPosition: _position != null,
        showDistance: !widget.preview,
        countResults: (draft) => _matchingProducers(draft).length,
      ),
    );
    if (!mounted || selected == null || selected == _filters) return;
    final areaChanged =
        selected.province != _filters.province ||
        selected.canton != _filters.canton;
    setState(() => _filters = selected);
    if (!widget.preview) {
      context.read<UsageAnalytics?>()?.record(UsageEvent.mapFilterUsed);
    }
    if (!areaChanged || selected.province == null) return;

    final provinces = await _catalogFuture;
    if (mounted && _filters == selected) {
      _recenterMapToArea(provinces, cantonName: selected.canton);
    }
  }

  void _recenterMapToArea(
    List<EcuadorProvince> provinces, {
    String? cantonName,
  }) {
    if (_mapCamera == null) return;
    final province = provinces
        .where((item) => item.name == _filters.province)
        .firstOrNull;
    if (province == null) return;
    if (cantonName != null) {
      final canton = province.cantons
          .where((item) => item.name == cantonName)
          .firstOrNull;
      if (canton != null) {
        _moveAbovePanel(LatLng(canton.latitude, canton.longitude), 10.5);
        return;
      }
    }
    _moveAbovePanel(LatLng(province.latitude, province.longitude), 7.2);
  }

  void _moveAbovePanel(LatLng point, double zoom) {
    _controller.move(
      point,
      zoom,
      offset: Offset(
        0,
        -_controller.camera.nonRotatedSize.y *
            (_mapPanel.isAttached
                ? _mapPanel.size
                : AgroMapPanel.minimum(_controller.camera.nonRotatedSize.y)) /
            2,
      ),
    );
  }

  Widget _buildMapPanel(
    List<ProducerMapEntry> visible, {
    required bool canPlan,
    required bool isBuyer,
  }) {
    final route = _activeRoute;
    final routesTab = canPlan && _routesTab;
    final empty =
        !routesTab &&
        route == null &&
        !_routeLoading &&
        !_loading &&
        _error == null &&
        visible.isEmpty;
    final constrainedSearch =
        _query.isNotEmpty || _filters != defaultMapFilters;
    return AgroMapPanel(
      controller: _mapPanel,
      title: _routeLoading
          ? 'Calculando ruta…'
          : route != null
          ? 'Detalles de la ruta'
          : routesTab
          ? 'Recorridos'
          : empty
          ? 'Sin resultados'
          : 'Productores · ${visible.length}',
      subtitle: route != null
          ? _routeDestination
          : routesTab
          ? 'Organiza tus salidas y visitas'
          : empty
          ? 'Revisa los filtros o amplía la búsqueda'
          : 'Explora el mapa o busca productos',
      persistentFooter: empty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: OutlinedButton.icon(
                onPressed: constrainedSearch
                    ? () {
                        FocusScope.of(context).unfocus();
                        setState(() {
                          _query = '';
                          _searchController.clear();
                          _filters = defaultMapFilters;
                        });
                      }
                    : _showFilters,
                icon: Icon(
                  constrainedSearch
                      ? Icons.filter_alt_off_outlined
                      : Icons.tune_rounded,
                ),
                label: Text(
                  constrainedSearch
                      ? 'Quitar búsqueda y filtros'
                      : 'Revisar filtros',
                ),
              ),
            )
          : null,
      slivers: [
        if (route != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: MapRoutePanel(
                route: route,
                destination: _routeDestination ?? 'productor',
                onClose: _closeRoute,
              ),
            ),
          )
        else if (_routeLoading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: AgroBrandLoading('Calculando ruta…', compact: true),
            ),
          )
        else ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      selected: !routesTab,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          backgroundColor: !routesTab
                              ? AppColors.primarySurface
                              : null,
                        ),
                        onPressed: () => setState(() => _routesTab = false),
                        icon: const Icon(Icons.agriculture_outlined),
                        label: const Text('Productores'),
                      ),
                    ),
                  ),
                  if (canPlan) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Semantics(
                        selected: routesTab,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            backgroundColor: routesTab
                                ? AppColors.primarySurface
                                : null,
                          ),
                          onPressed: () => setState(() => _routesTab = true),
                          icon: const Icon(Icons.route_outlined),
                          label: const Text('Recorridos'),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (routesTab)
            SliverList.list(
              children: [
                ListTile(
                  leading: const Icon(Icons.add_location_alt_outlined),
                  title: const Text('Guardar punto frecuente'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.pushOnce(
                    AppRoutes.newFrequentPoint,
                    extra: _mapCamera?.center,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.route_outlined),
                  title: const Text('Crear recorrido'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.pushOnce(
                    AppRoutes.journeyPlanner,
                    extra: _mapCamera?.center,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.bookmarks_outlined),
                  title: const Text('Mis recorridos'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.pushOnce(AppRoutes.producerRoutes),
                ),
              ],
            )
          else ...[
            if (isBuyer)
              SliverToBoxAdapter(
                child: ListTile(
                  leading: const Icon(Icons.route_outlined),
                  title: const Text('Recorridos compartidos'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushPageOnce(
                    context,
                    AgroPageRoute(
                      builder: (_) =>
                          SharedJourneysView(showTiles: widget.showTiles),
                    ),
                    rootNavigator: true,
                  ),
                ),
              ),
            SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final entry = visible[index];
                return ListTile(
                  leading: const Icon(
                    Icons.agriculture_outlined,
                    color: AppColors.primary,
                  ),
                  title: Text(entry.location.alias),
                  subtitle: Text(
                    '${entry.location.placeName} · ${entry.products.length} '
                    '${entry.products.length == 1 ? 'producto' : 'productos'}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showProducer(entry),
                );
              },
            ),
          ],
        ],
      ],
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _features.removeListener(_deviceFeaturesChanged);
    _refreshRegistry?.unregister(AppRoutes.map);
    _tileTimeout?.cancel();
    _freshnessTimer?.cancel();
    _producerData.removeListener(_producersChanged);
    _producerData.dispose();
    _mapPanel.dispose();
    _controller.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => JourneyDesign(builder: _buildContent);

  Widget _buildContent(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (mapContext, constraints) =>
            _buildMap(mapContext, constraints.maxHeight),
      ),
    );
  }

  Widget? _buildLoadStatus() {
    final dataError = _error;
    final tileError = _tiles == _MapTiles.failed;
    if (dataError == null &&
        !tileError &&
        !_loading &&
        _tiles != _MapTiles.loading) {
      return null;
    }
    final hasError = dataError != null || tileError;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: hasError
          ? Row(
              children: [
                const Icon(Icons.cloud_off_outlined, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tileError
                        ? 'No se pudo cargar el mapa.'
                        : '$dataError${_entries.isEmpty ? "" : " Se conservan los datos anteriores."}',
                  ),
                ),
                IconButton(
                  tooltip: 'Reintentar',
                  onPressed: () {
                    if (tileError) _retryTiles();
                    if (dataError != null) unawaited(_load(force: true));
                  },
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            )
          : AgroBrandLoading(
              _tiles == _MapTiles.loading
                  ? 'Cargando mapa base…'
                  : 'Cargando productores…',
              compact: true,
            ),
    );
  }

  Widget _buildMapControls() {
    final hasFilters = _filters != defaultMapFilters;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Material(
            color: AppColors.surface,
            elevation: 1,
            borderRadius: BorderRadius.circular(16),
            child: TextField(
              controller: _searchController,
              style: Theme.of(context).textTheme.bodyMedium,
              onChanged: (v) => setState(() => _query = v),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
              decoration: InputDecoration(
                hintText: 'Productor o producto',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Limpiar búsqueda',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close),
                      ),
                filled: true,
                fillColor: AppColors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: AppColors.inputBorder),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Material(
          color: AppColors.surface,
          elevation: 1,
          borderRadius: BorderRadius.circular(16),
          child: IconButton(
            tooltip: 'Filtrar productores',
            onPressed: _showFilters,
            style: IconButton.styleFrom(
              minimumSize: const Size(56, 56),
              foregroundColor: hasFilters
                  ? AppColors.primary
                  : AppColors.textPrimary,
            ),
            icon: Badge(
              isLabelVisible: hasFilters,
              smallSize: 6,
              child: const Icon(Icons.tune_rounded),
            ),
          ),
        ),
      ],
    );
  }

  Marker _mapPoint(
    LatLng point, {
    required String label,
    required IconData icon,
    required Color color,
  }) => Marker(
    point: point,
    width: 40,
    height: 40,
    child: Semantics(
      label: label,
      child: Material(
        elevation: 1,
        color: color == AppColors.info ? color.withValues(alpha: .16) : color,
        shape: CircleBorder(
          side: color == AppColors.info
              ? BorderSide.none
              : const BorderSide(color: AppColors.surface, width: 3),
        ),
        child: color == AppColors.info
            ? Center(
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.info,
                    border: Border.all(color: AppColors.surface, width: 3),
                  ),
                ),
              )
            : Icon(icon, color: AppColors.surface, size: 19),
      ),
    ),
  );

  Widget _buildCartography(
    List<ProducerMapEntry> visible,
    RoutePreview? route,
  ) {
    final key = (
      _entries,
      _query,
      _selectedProducer,
      _filters,
      _position,
      route,
      _tileAttempt,
      _clusterZoomLevel,
      _mapCamera == null,
      widget.showTiles,
      Theme.of(context),
      MediaQuery.textScalerOf(context),
    );
    // Panel and search visibility do not change cartography or its camera.
    if (_surfaceKey == key && _mapSurface != null) return _mapSurface!;
    _surfaceKey = key;
    return _mapSurface = FlutterMap(
      mapController: _controller,
      options: MapOptions(
        initialCenter: LatLng(-1.67, -78.65),
        initialZoom: 7.5,
        onTap: (_, _) {
          FocusScope.of(context).unfocus();
          if (_selectedProducer != null)
            setState(() => _selectedProducer = null);
        },
        onMapReady: () {
          if (!mounted) return;
          final camera = _controller.camera;
          setState(() {
            _mapCamera = camera;
            _clusterZoomLevel = camera.zoom.floor();
          });
          _load();
          if (_mapIsActive) unawaited(_refreshNearby());
        },
        onPositionChanged: (camera, hasGesture) {
          if (hasGesture) _userMovedMap = true;
          final zoomLevel = camera.zoom.floor();
          if (_mapCamera == null || zoomLevel != _clusterZoomLevel) {
            setState(() {
              _mapCamera = camera;
              _clusterZoomLevel = zoomLevel;
            });
          } else {
            // Panning translates every marker equally; cluster membership
            // changes only with zoom, so avoid rebuilding on every drag.
            _mapCamera = camera;
          }
        },
      ),
      children: [
        if (widget.showTiles)
          AgroMapTiles(
            key: ValueKey(_tileAttempt), tileProvider: _tileProvider,
            tileBuilder: _observeTile, onTileError: _scheduleTileCheck, showStatus: false,
          ),
        if (_position != null && route == null)
          CircleLayer(
            circles: [
              CircleMarker(
                point: _position!,
                radius: _filters.radiusKm * 1000,
                useRadiusInMeter: true,
                color: AppColors.primary.withValues(alpha: .06),
                borderColor: AppColors.primary.withValues(alpha: .42),
                borderStrokeWidth: 1.5,
              ),
            ],
          ),
        if (route != null)
          PolylineLayer(
            polylines: [
              Polyline(
                points: route.points,
                strokeWidth: 4.5,
                color: AppColors.primary,
                borderStrokeWidth: 2.5,
                borderColor: AppColors.surface,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            if (route == null) ...[
              ..._producerMarkers(visible),
              if (_position case final position?)
                _mapPoint(
                  position,
                  label: 'Tu ubicación',
                  icon: Icons.my_location_rounded,
                  color: AppColors.info,
                ),
            ] else if (route.points.isNotEmpty) ...[
              _mapPoint(
                route.points.first,
                label: 'Origen de la ruta',
                icon: Icons.my_location_rounded,
                color: AppColors.info,
              ),
              _mapPoint(
                route.points.last,
                label: 'Destino de la ruta',
                icon: Icons.flag_rounded,
                color: AppColors.primaryDark,
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildMap(BuildContext context, double height) {
    final visible = _visible;
    final route = _activeRoute;
    final isBuyer =
        !widget.preview &&
        context.select<AuthViewModel?, bool>(
          (auth) => auth?.selectedRole == UserRole.buyer,
        );
    final canPlan =
        !widget.preview &&
        context.select<AuthViewModel?, bool>(
          (auth) =>
              auth?.selectedRole == UserRole.producer &&
              auth?.isVerifiedAdministrator != true,
        );
    return Stack(
      children: [
        _buildCartography(visible, route),
        Positioned(
          top: 16,
          left: AgroUi.inset,
          right: AgroUi.inset,
          child: SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.topRight,
              child: _buildMapControls(),
            ),
          ),
        ),
        if (_buildLoadStatus() case final status?)
          Positioned(
            top:
                24 +
                math.max(
                  56,
                  MediaQuery.textScalerOf(context).scale(14) * 1.4 + 32,
                ),
            left: 16,
            right: 16,
            child: SafeArea(
              bottom: false,
              child: Material(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: status,
                ),
              ),
            ),
          ),
        AgroPanelControls(
          animation: _mapPanel,
          builder: (context, _) => Positioned(
            left: 8,
            bottom:
                8 +
                height *
                    (_mapPanel.isAttached
                        ? _mapPanel.size
                        : AgroMapPanel.minimum(height)),
            child: const MapAttribution(),
          ),
        ),
        if (!widget.preview && View.of(context).viewInsets.bottom == 0)
          AgroPanelControls(
            animation: _mapPanel,
            builder: (context, _) => Positioned(
              right: 16,
              bottom:
                  16 +
                  height *
                      (_mapPanel.isAttached
                          ? _mapPanel.size
                          : AgroMapPanel.minimum(height)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton.filled(
                    tooltip: 'Abrir asistente AGRO+',
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.surface,
                    ),
                    onPressed: () => context.pushOnce(AppRoutes.assistant),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 22),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: _locationAllowed
                        ? 'Centrar mi ubicación'
                        : 'Buscar cerca de mí',
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: AppColors.surface,
                      foregroundColor: _locationAllowed
                          ? AppColors.info
                          : AppColors.primary,
                    ),
                    onPressed: () => _refreshNearby(userRequested: true),
                    icon: const Icon(Icons.my_location_rounded),
                  ),
                ],
              ),
            ),
          ),
        _buildMapPanel(visible, canPlan: canPlan, isBuyer: isBuyer),
      ],
    );
  }
}
