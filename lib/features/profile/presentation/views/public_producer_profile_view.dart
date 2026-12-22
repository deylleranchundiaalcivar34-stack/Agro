import '../../../../core/widgets/agro_feedback.dart';
import 'dart:async';

import '../../../../core/router/navigation.dart';
import '../../../../core/widgets/skeleton_block.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../../core/network/agro_image_source.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../map/data/models/public_producer_location.dart';
import '../../../map/data/repositories/public_location_repository.dart';
import '../../../map/presentation/widgets/map_point_picker.dart';
import '../../data/models/public_contact_profile.dart';
import '../../data/repositories/public_contact_profile_repository.dart';
import '../widgets/public_profile_avatar.dart';
import '../../../products/data/models/agricultural_product.dart';
import '../../../products/data/repositories/products_repository.dart';
import '../../../producer_routes/data/models/shared_journey.dart';
import '../../../producer_routes/data/models/journey_schedule.dart';
import '../../../producer_routes/data/repositories/journey_sharing_repository.dart';
import '../../../producer_routes/data/repositories/visit_requests_repository.dart';
import '../../../producer_routes/presentation/viewmodels/journey_sharing_viewmodel.dart';
import '../../../producer_routes/presentation/views/shared_journeys_view.dart';
import '../../../producer_routes/presentation/views/journey_execution_view.dart'
    show executionStateLabel;

/// Presenta la informacion publica de un productor.
class PublicProducerProfileView extends StatefulWidget {
  const PublicProducerProfileView({
    super.key,
    required this.producerId,
    this.locationRepository,
    this.productsRepository,
    this.contactProfilesRepository,
    this.journeysRepository,
    this.visitRequestsRepository,
    this.showMapTiles = true,
  });

  final String producerId;
  final PublicLocationRepository? locationRepository;
  final ProductsRepository? productsRepository;
  final PublicContactProfileRepository? contactProfilesRepository;
  final JourneySharingRepository? journeysRepository;
  final VisitRequestsRepository? visitRequestsRepository;
  final bool showMapTiles;

  @override
  State<PublicProducerProfileView> createState() =>
      _PublicProducerProfileViewState();
}

/// Carga el perfil publico y sus productos.
class _PublicProducerProfileViewState extends State<PublicProducerProfileView>
    with WidgetsBindingObserver {
  late final PublicLocationRepository _locations =
      widget.locationRepository ??
      PublicLocationRepository(supabaseService: SupabaseService());
  late final ProductsRepository _products =
      widget.productsRepository ??
      ProductsRepository(supabaseService: SupabaseService());
  late final PublicContactProfileRepository _contactProfiles =
      widget.contactProfilesRepository ??
      PublicContactProfileRepository(supabaseService: SupabaseService());
  late SharedJourneysViewModel _journeys = SharedJourneysViewModel(
    widget.journeysRepository ?? JourneySharingRepository(),
    producerId: widget.producerId,
  );
  final _scroll = ScrollController();
  final _locationMap = MapController();
  bool _showLocation = false;
  bool _foreground = true, _visible = true, _openingProduct = false;
  bool _productsLoading = true;
  String? _productsError;
  int _generation = 0;

  PublicProducerLocation? _location;
  PublicContactProfile? _contactProfile;
  List<AgriculturalProduct> _productsForProducer = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _syncJourneys();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncJourneys();
  }

  void _syncJourneys() =>
      _journeys.visible(_foreground && _visible && _location != null);
  @override
  void didUpdateWidget(PublicProducerProfileView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.producerId != widget.producerId) {
      _journeys.dispose();
      _journeys = SharedJourneysViewModel(
        widget.journeysRepository ?? JourneySharingRepository(),
        producerId: widget.producerId,
      );
      _location = null;
      _contactProfile = null;
      _productsForProducer = const [];
      _openingProduct = false;
      _showLocation = false;
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _journeys.dispose();
    _scroll.dispose();
    _locationMap.dispose();
    super.dispose();
  }

  bool _publicProduct(AgriculturalProduct p) =>
      p.producerId == widget.producerId &&
      p.isPublished &&
      p.availableQuantity > 0 &&
      (p.isPresale || p.isDirectSale || p.isAlternativeChannels);

  Future<void> _refreshProducts([int? generation]) async {
    final token = generation ?? _generation;
    setState(() {
      _productsLoading = true;
      _productsError = null;
    });
    try {
      final rows = await _products
          .getPublishedProductsForProducer(widget.producerId)
          .timeout(const Duration(seconds: 12));
      if (!mounted || token != _generation) return;
      setState(
        () => _productsForProducer = rows.where(_publicProduct).toList(),
      );
    } catch (_) {
      if (!mounted || token != _generation) return;
      setState(() {
        _productsForProducer = const [];
        _productsError = 'No se pudieron actualizar las publicaciones.';
      });
    } finally {
      if (mounted && token == _generation)
        setState(() => _productsLoading = false);
    }
  }

  Future<void> _openProduct(AgriculturalProduct product) async {
    if (_openingProduct) return;
    _openingProduct = true;
    final token = _generation;
    void unavailable([
      String message = 'Esta publicación ya no está disponible en el perfil.',
    ]) {
      if (!mounted || token != _generation) return;
      setState(
        () => _productsForProducer = _productsForProducer
            .where((p) => p.id != product.id)
            .toList(),
      );
      ScaffoldMessenger.of(context)
          .showAgroSnackBar(SnackBar(content: Text(message)));
    }

    try {
      final current = await _products
          .getPublishedProduct(product.id)
          .timeout(const Duration(seconds: 12));
      if (!mounted || token != _generation) return;
      if (current == null || !_publicProduct(current)) {
        unavailable();
        await _refreshProducts();
        return;
      }
      // Permitir volver al mismo detalle que permanece debajo del perfil; el bloqueo es local.
      await context.push<void>(
        Uri(pathSegments: [...AppRoutes.products.split('/'), product.id])
            .toString(),
      );
      if (!mounted || token != _generation) return;
      await _refreshProducts();
      if (_productsError == null &&
          !_productsForProducer.any((p) => p.id == product.id))
        unavailable();
    } catch (_) {
      if (mounted && token == _generation) {
        unavailable(
          'No se pudo verificar la publicación. Actualiza e inténtalo de nuevo.',
        );
        await _refreshProducts();
      }
    } finally {
      if (token == _generation) _openingProduct = false;
    }
  }

  Future<void> _openJourney([SharedJourney? journey]) async {
    await pushPageOnce(
      context,
      AgroPageRoute(
        builder: (_) => SharedJourneysView(
          key: ValueKey((widget.producerId, journey?.id)),
          repository: widget.journeysRepository,
          producerId: widget.producerId,
          initialJourneyId: journey?.id,
          showLiveLocation: false,
          visitRequestsRepository: widget.visitRequestsRepository,
          showTiles: widget.showMapTiles,
        ),
      ),
      rootNavigator: true,
    );
    if (mounted) {
      _syncJourneys();
      await _journeys.load();
    }
  }

  String _journeySummary(SharedJourney journey) {
    final date = journey.points
        .where((p) => p.arrival != null)
        .firstOrNull
        ?.arrival;
    return '${executionStateLabel(journey.state)} · ${journey.points.length} puntos publicados'
        '${date == null ? ' · Horarios no compartidos' : ' · Parada: ${EcuadorClock.format(date)} · Ecuador'}';
  }

  Future<void> _load() async {
    final token = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    final products = _refreshProducts(token);
    try {
      final results = await Future.wait([
        _locations
            .getPublishedForProducer(widget.producerId)
            .timeout(const Duration(seconds: 12)),
        _contactProfiles
            .getMany([widget.producerId])
            .timeout(const Duration(seconds: 12))
            .catchError((_) => <String, PublicContactProfile>{}),
      ]);
      if (!mounted || token != _generation) return;
      final contactProfiles = results[1] as Map<String, PublicContactProfile>;
      setState(() {
        _location = results[0] as PublicProducerLocation?;
        _contactProfile = contactProfiles[widget.producerId];
        _loading = false;
      });
      _syncJourneys();
    } catch (_) {
      if (!mounted || token != _generation) return;
      setState(() {
        _error = 'No se pudo cargar el perfil. Intenta de nuevo.';
        _location = null;
        _loading = false;
      });
      _syncJourneys();
    }
    await products;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: const AgroPageAppBar(title: 'Perfil del productor'),
    body: SafeArea(
      top: false,
      child: _loading && _location == null
          ? const Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                children: [
                  SkeletonBlock(height: 110),
                  SizedBox(height: 16),
                  SkeletonBlock(height: 68),
                  SizedBox(height: 10),
                  SkeletonBlock(height: 68),
                ],
              ),
            )
          : _error != null
          ? _ErrorState(message: _error!, onRetry: _load)
          : _location == null
          ? const _NotPublicState()
          : _profile(context, _location!),
    ),
  );

  Widget _profile(BuildContext context, PublicProducerLocation location) {
    final theme = Theme.of(context);
    final productCount = _productsForProducer.length;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: PageStorageKey('public-producer-${widget.producerId}'),
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primary, AppColors.primaryDark],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                PublicProfileAvatar(
                  radius: 32,
                  initial: location.alias,
                  imageUrl: _contactProfile?.avatarUrl,
                  backgroundColor: AppColors.surface,
                  foregroundColor: AppColors.primaryDark,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _contactProfile?.displayName.trim().isNotEmpty == true
                            ? _contactProfile!.displayName
                            : location.alias,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: AppColors.surface,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 18,
                            color: AppColors.surface,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              '${location.placeName} · zona aproximada',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: AppColors.surface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ExpansionTile(
            key: PageStorageKey('producer-zone-${widget.producerId}'),
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.map_outlined, color: AppColors.primary),
            title: const Text('Ver zona en el mapa'),
            onExpansionChanged: (value) =>
                setState(() => _showLocation = value),
            children: [
              if (_showLocation)
                SizedBox(
                  height: 220,
                  child: MapPointPicker(
                    controller: _locationMap,
                    initialCenter: LatLng(
                      location.latitude,
                      location.longitude,
                    ),
                    selectedPoint: LatLng(
                      location.latitude,
                      location.longitude,
                    ),
                    initialZoom: 12,
                    onMapReady: () {},
                    onSelect: (_) {},
                    readOnly: true,
                    showTiles: widget.showMapTiles,
                  ),
                ),
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Zona aproximada publicada por el productor.'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Productos publicados',
                  style: theme.textTheme.titleLarge,
                ),
              ),
              Text(
                '$productCount ${productCount == 1 ? 'producto' : 'productos'}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_productsLoading && _productsForProducer.isEmpty)
            const SkeletonBlock(height: 68)
          else if (_productsError != null)
            ListTile(
              title: Text(_productsError!),
              trailing: IconButton(
                tooltip: 'Actualizar productos',
                icon: const Icon(Icons.refresh),
                onPressed: _refreshProducts,
              ),
            )
          else if (_productsForProducer.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Text('Este productor no tiene productos disponibles.'),
              ),
            )
          else
            ..._productsForProducer.map(
              (product) => _ProductTile(
                product: product,
                onTap: () => _openProduct(product),
              ),
            ),
          ListenableBuilder(
            listenable: _journeys,
            builder: (context, _) {
              final rows = _journeys.rows;
              if (_journeys.loading && !_journeys.hasLoaded)
                return const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: SkeletonBlock(height: 56),
                );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 16),
                  Text(
                    'Recorridos del productor',
                    style: theme.textTheme.titleLarge,
                  ),
                  if (_journeys.unavailable)
                    const Text(
                      'La consulta de recorridos requiere habilitación en el servidor.',
                    ),
                  if (rows.isEmpty &&
                      _journeys.error == null &&
                      !_journeys.unavailable)
                    const Text(
                      'Este productor no tiene recorridos públicos disponibles para visualizar.',
                    ),
                  if (_journeys.error != null) ...[
                    Text(_journeys.error!),
                    if (!_journeys.accessDenied)
                      TextButton(
                        onPressed: _journeys.loading ? null : _journeys.load,
                        child: const Text(
                          'Recorridos no disponibles. Reintentar',
                        ),
                      ),
                  ],
                  for (final journey in rows.take(3))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.route_outlined,
                        color: AppColors.primary,
                      ),
                      title: Text(
                        journey.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(_journeySummary(journey)),
                      trailing: Text(
                        'Ver recorrido',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppColors.primary,
                        ),
                      ),
                      onTap: () => _openJourney(journey),
                    ),
                  if (rows.length > 3)
                    TextButton(
                      onPressed: _openJourney,
                      child: Text('Ver los ${rows.length} recorridos'),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Presenta un producto dentro del perfil publico.
class _ProductTile extends StatelessWidget {
  const _ProductTile({required this.product, required this.onTap});
  final AgriculturalProduct product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final image = product.imagenUrl ?? product.fotografias.firstOrNull;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 56,
            height: 56,
            child: image == null || image.isEmpty
                ? const ColoredBox(
                    color: AppColors.primarySurface,
                    child: Icon(Icons.eco_outlined, color: AppColors.primary),
                  )
                : CachedNetworkImage(
                    imageUrl: AgroImageSource.thumbnail(
                      image,
                      AgroImageSource.pixels(
                        56,
                        MediaQuery.devicePixelRatioOf(context),
                      ),
                    ),
                    memCacheWidth: AgroImageSource.pixels(
                      56,
                      MediaQuery.devicePixelRatioOf(context),
                    ),
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => const ColoredBox(
                      color: AppColors.primarySurface,
                      child: Icon(Icons.eco_outlined, color: AppColors.primary),
                    ),
                  ),
          ),
        ),
        title: Text(product.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${product.phaseName} · ${product.priceWithUnit}'
          '${product.isPresale ? '\nDisponibilidad estimada: ${product.harvestLabel ?? 'por confirmar'}' : ''}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

/// Informa que el perfil publico no esta disponible.
class _NotPublicState extends StatelessWidget {
  const _NotPublicState();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.storefront_outlined,
            size: 60,
            color: AppColors.textSecondary,
          ),
          const SizedBox(height: 16),
          Text(
            'Este productor no tiene un perfil publico.',
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          const Text(
            'Solo mostramos la zona que la persona decidio publicar.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}

/// Presenta un fallo y las opciones disponibles.
class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.error_outline, size: 56, color: AppColors.error),
        const SizedBox(height: 12),
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('Reintentar'),
        ),
      ],
    ),
  );
}
