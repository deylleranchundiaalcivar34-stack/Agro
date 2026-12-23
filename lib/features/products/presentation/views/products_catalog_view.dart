import '../../../../core/router/navigation.dart';
import '../viewmodels/catalogue_paging_viewmodel.dart';
// Catalogo adaptable con busqueda local, filtros por categoria y acceso al detalle de cada lote.

import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/product_scaffold.dart';
import '../widgets/catalogue_filter_sheet.dart';
import '../widgets/product_search_field.dart';
import '../../data/repositories/product_search_history.dart';
import '../../../../core/constants/app_durations.dart';

import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/marketplace_revision.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../../core/analytics/usage_analytics.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../../core/widgets/agro_loading.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../chat/data/models/contact_request.dart';
import '../../../chat/data/repositories/contact_requests_repository.dart';
import '../../../chat/presentation/widgets/organic_consultation_form_sheet.dart';
import '../../../main/presentation/views/main_navigation_view.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/product_phase.dart';
import '../../data/models/organic_offer.dart';
import '../../data/models/phase_proposal.dart';
import '../viewmodels/organic_offers_viewmodel.dart';
import '../viewmodels/phase_viewmodel.dart';
import '../../data/models/product_inventory.dart';
import '../viewmodels/products_viewmodel.dart';
import '../widgets/agricultural_type_selector.dart';
import '../widgets/organic_offer_card.dart';
import '../widgets/organic_offer_management_panel.dart';
import '../widgets/product_card.dart';
import 'product_inventory_view.dart';

/// Pantalla de publicaciones activas; conserva el buscador y la categoria seleccionada.
class ProductsCatalogView extends StatefulWidget {
  const ProductsCatalogView({
    super.key,
    this.initialQuery = '',
    this.initialCategory,
    this.initialMine = false,
    this.initialProductIds,
    this.initialOrganic = false,
    this.preview = false,
    this.typesEnabled,
    this.organicEnabled,
    this.contactRequestsRepository,
  });

  final String initialQuery;
  final String? initialCategory;
  final bool initialMine;
  final List<String>? initialProductIds;
  final bool initialOrganic;
  final bool preview;
  final bool? typesEnabled;
  final bool? organicEnabled;
  final ContactRequestsRepository? contactRequestsRepository;

  @override
  State<ProductsCatalogView> createState() => _ProductsCatalogViewState();
}

/// Gestiona los filtros y la carga de publicaciones.
class _ProductsCatalogViewState extends State<ProductsCatalogView> {
  ModuleRefreshRegistry? _refreshRegistry;
  // El catalogo pagina en el servidor; las publicaciones privadas conservan sus filtros locales.
  late String _query = widget.initialQuery;
  late String? _category = widget.initialCategory;
  ProductPhase? _phase;
  late List<String>? _resultIds = widget.initialProductIds;
  final _searchController = TextEditingController();
  Timer? _analyticsSearchTimer, _queryTimer, _freshnessTimer;
  CataloguePagingViewModel? _paging;
  OrganicCatalogViewModel? _organicCatalog;
  late bool _organicTab;
  bool _consultingOrganic = false;

  Future<void> _consultOrganicOffer(
    OrganicOffer offer,
    bool organicEnabled,
  ) async {
    if (!mounted || _consultingOrganic) return;
    _consultingOrganic = true;
    try {
      final repository =
          widget.contactRequestsRepository ??
          ContactRequestsRepository(
            supabaseService: SupabaseService(),
            organicEnabled: organicEnabled,
          );
      final account = repository.currentUserId;
      if (account.isEmpty) return;
      final request = await showModalBottomSheet<ContactRequest>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        builder: (_) => OrganicConsultationFormSheet(
          offer: offer,
          repository: repository,
          account: account,
        ),
      );
      if (request == null || !mounted || repository.currentUserId != account) {
        return;
      }
      final chatId = request.chatId;
      if (chatId == null || chatId.isEmpty) return;
      final location = Uri(
        pathSegments: [...AppRoutes.chatList.split('/'), chatId],
        queryParameters: {'solicitud': request.id},
      ).toString();
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        await router.push<void>(location);
      }
      if (mounted) unawaited(_loadOrganicCatalog(force: true));
    } finally {
      _consultingOrganic = false;
    }
  }

  void _organicChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadOrganicCatalog({bool force = false}) async {
    if (!mounted) return;
    final vm = context.read<ProductsViewModel>();
    final enabled = widget.organicEnabled ?? vm.organicEnabled;
    if (!enabled || widget.preview) return;
    final auth = context.read<AuthViewModel>();
    final role = auth.selectedRole;
    if (auth.currentUser == null ||
        (role != UserRole.buyer && role != UserRole.producer)) {
      return;
    }
    if (_organicCatalog == null || _organicCatalog!.isEnabled != enabled) {
      _organicCatalog?.removeListener(_organicChanged);
      _organicCatalog?.dispose();
      _organicCatalog = vm.createOrganicCatalogViewModel(
        enabledOverride: enabled,
      )..addListener(_organicChanged);
      if (mounted) setState(() {});
    }
    await _organicCatalog!.load(force: force);
  }

  // La revisión descarta páginas anteriores tras una operación confirmada.
  void _marketplaceChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !TickerMode.valuesOf(context).enabled) return;
      final vm = context.read<ProductsViewModel>();
      if (_mine && context.read<AuthViewModel>().showsProducerNavigation) {
        unawaited(vm.loadMyPublications());
      } else {
        unawaited(_loadPage());
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _pageChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadPage({bool force = false}) async {
    if (!mounted) return;
    final auth = context.read<AuthViewModel>();
    if (_mine && !widget.preview && auth.showsProducerNavigation) {
      return;
    }
    final vm = context.read<ProductsViewModel>();
    if (_paging == null) {
      _paging = vm.createCataloguePager(productIds: _resultIds);
      _paging!.addListener(_pageChanged);
      _pageChanged();
    }
    await _paging!.load(
      query: _query,
      category: _category,
      phase: _phase,
      excludedProducer: !widget.preview && auth.showsProducerNavigation
          ? auth.currentUser?.id
          : null,
      force: force,
    );
  }

  void _applyFilters(CatalogueFilters filters) {
    if (_category == filters.category &&
        _phase == filters.phase &&
        _visibility == filters.visibility) {
      return;
    }
    setState(() {
      _category = filters.category;
      _phase = filters.phase;
      _visibility = filters.visibility;
    });
    _queryTimer?.cancel();
    unawaited(_loadPage());
  }

  Future<void> _openFilters(
    ProductsViewModel vm, {
    bool categoriesOnly = false,
  }) async {
    FocusScope.of(context).unfocus();
    final auth = context.read<AuthViewModel>();
    final account = auth.currentUser?.id;
    final role = auth.selectedRole;
    final filters = await showModalBottomSheet<CatalogueFilters>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      sheetAnimationStyle: AnimationStyle(
        duration: AppDurations.resolve(context, AppDurations.routeTransition),
        reverseDuration: AppDurations.resolve(
          context,
          AppDurations.routeTransition,
        ),
      ),
      builder: (_) => CatalogueFilterSheet(
        initial: (category: _category, phase: _phase, visibility: _visibility),
        categories: vm.categories.map((category) => category.name).toList(),
        categoriesOnly: categoriesOnly,
        mine: _mine && auth.showsProducerNavigation,
        visible: vm.myPublicationsVisible,
        hidden: vm.myPublicationsHidden,
        categoryError: vm.categoryError,
      ),
    );
    if (!mounted ||
        filters == null ||
        auth.currentUser?.id != account ||
        auth.selectedRole != role) {
      return;
    }
    _applyFilters(filters);
  }

  void _resetFilters() {
    _searchController.clear();
    _queryTimer?.cancel();
    _analyticsSearchTimer?.cancel();
    setState(() {
      _query = '';
      _category = null;
      _phase = null;
      _visibility = null;
      _searchCounted = false;
    });
    unawaited(_loadPage());
  }

  void _submitQuery(String value) {
    _queryTimer?.cancel();
    unawaited(_loadPage());
  }

  bool _searchCounted = false;
  late bool _mine;
  bool? _visibility;
  String? _observedOwner;
  bool _ownerBound = false;
  final _cardHeights = <AgriculturalProduct, double>{};
  Object? _cardLayout;
  List<AgriculturalProduct>? _measuredProducts;

  @override
  void didUpdateWidget(covariant ProductsCatalogView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialQuery != widget.initialQuery ||
        oldWidget.initialCategory != widget.initialCategory ||
        oldWidget.initialMine != widget.initialMine ||
        oldWidget.initialProductIds?.join(',') !=
            widget.initialProductIds?.join(',')) {
      _paging?.removeListener(_pageChanged);
      _paging?.dispose();
      _paging = null;
      _resultIds = widget.initialProductIds;
      _query = widget.initialQuery;
      _category = widget.initialCategory;
      _phase = null;
      _mine = widget.initialMine && !widget.preview;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadPage());
      });
      _searchController.value = TextEditingValue(
        text: widget.initialQuery,
        selection: TextSelection.collapsed(offset: widget.initialQuery.length),
      );
      if (widget.initialMine &&
          context.read<AuthViewModel>().showsProducerNavigation) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            context.read<ProductsViewModel>().loadMyPublications();
          }
        });
      }
    }
  }

  void _changeQuery(String value) {
    setState(() => _query = value);
    _queryTimer?.cancel();
    if (!_organicTab && !_mine) {
      _queryTimer = Timer(
        const Duration(milliseconds: 400),
        () => unawaited(_loadPage()),
      );
    }
    _analyticsSearchTimer?.cancel();
    final length = value.trim().length;
    if (length == 0) _searchCounted = false;
    if (widget.preview || _mine || _searchCounted || length < 2) return;
    final analytics = context.read<UsageAnalytics?>();
    if (analytics == null || !analytics.canRecord) return;
    _analyticsSearchTimer = Timer(const Duration(milliseconds: 400), () {
      if (!mounted ||
          _mine ||
          !TickerMode.valuesOf(context).enabled ||
          !analytics.canRecord) {
        return;
      }
      _searchCounted = true;
      analytics.record(UsageEvent.catalogSearch);
    });
  }

  Future<void> _openDetail(
    String location,
    ProductsViewModel vm,
    bool mine,
  ) async {
    final before = MarketplaceRevision.value;
    await context.pushOnce(location);
    if (!mounted || !mine) return;
    unawaited(context.read<PhaseViewModel?>()?.refresh());
    if (MarketplaceRevision.value != before) {
      await vm.loadMyPublications(force: true);
    }
  }

  /// Al refrescar la vista privada se actualiza tambien el catalogo visible.
  Future<void> _refresh(ProductsViewModel vm) async {
    await Future.wait([vm.loadCatalogue(force: true), _loadPage(force: true)]);
    if (mounted && !_mine && _organicTab) {
      await _loadOrganicCatalog(force: true);
    }
    if (mounted &&
        _mine &&
        context.read<AuthViewModel>().showsProducerNavigation) {
      await vm.loadMyPublications(force: true);
      if (mounted) await context.read<PhaseViewModel?>()?.refresh();
    }
  }

  @override
  void initState() {
    super.initState();
    MarketplaceRevision.changes.addListener(_marketplaceChanged);
    _mine = widget.initialMine && !widget.preview;
    _organicTab = widget.initialOrganic && !_mine && !widget.preview;
    _searchController.text = widget.initialQuery;
    _freshnessTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted &&
          TickerMode.valuesOf(context).enabled &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(context.read<ProductsViewModel>().loadCategories());
        if (_mine &&
            !widget.preview &&
            context.read<AuthViewModel>().showsProducerNavigation) {
          context.read<ProductsViewModel>().loadMyPublications();
        } else {
          unawaited(_loadPage());
        }
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final viewModel = context.read<ProductsViewModel>();
      viewModel.loadCategories();
      unawaited(_loadPage());
      if (_mine && context.read<AuthViewModel>().showsProducerNavigation) {
        viewModel.loadMyPublications();
      } else if (_organicTab) {
        unawaited(_loadOrganicCatalog());
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_loadPage());
          if (_mine &&
              !widget.preview &&
              context.read<AuthViewModel>().showsProducerNavigation) {
            unawaited(context.read<ProductsViewModel>().loadMyPublications());
          }
        }
      });
    }
    final registry = ModuleRefreshScope.maybeOf(context);
    if (identical(registry, _refreshRegistry)) return;
    _refreshRegistry?.unregister(AppRoutes.products);
    _refreshRegistry = registry;
    _refreshRegistry?.register(AppRoutes.products, () {
      return _refresh(context.read<ProductsViewModel>());
    });
  }

  @override
  void dispose() {
    MarketplaceRevision.changes.removeListener(_marketplaceChanged);
    _refreshRegistry?.unregister(AppRoutes.products);
    _analyticsSearchTimer?.cancel();
    _queryTimer?.cancel();
    _freshnessTimer?.cancel();
    _paging?.removeListener(_pageChanged);
    _paging?.dispose();
    _organicCatalog?.removeListener(_organicChanged);
    _organicCatalog?.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final producer =
        !widget.preview &&
        context.select<AuthViewModel, bool>(
          (auth) => auth.showsProducerNavigation,
        );
    // Las publicaciones propias del administrador se consultan sin acciones de escritura.
    final readOnly = context.select<AuthViewModel, bool>(
      (auth) => auth.isAdminProducerMode,
    );
    final ownerId = context.select<AuthViewModel, String?>(
      (auth) => auth.currentUser?.id,
    );
    if (!_ownerBound || _observedOwner != ownerId) {
      if (_ownerBound) {
        _queryTimer?.cancel();
        _analyticsSearchTimer?.cancel();
        _query = '';
        _searchController.clear();
        _category = null;
        _visibility = null;
        _resultIds = null;
        _paging?.removeListener(_pageChanged);
        _paging?.dispose();
        _paging = null;
        _searchCounted = false;
      }
      _ownerBound = true;
      _observedOwner = ownerId;
      _phase = null;
      // Recargar la lista privada al cambiar de cuenta, sin mostrar datos de la sesion anterior.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (producer && _mine) {
          unawaited(
            context.read<ProductsViewModel>().loadMyPublications(force: true),
          );
        } else if (_organicTab) {
          unawaited(_loadOrganicCatalog(force: true));
        } else {
          unawaited(_loadPage());
        }
      });
    }
    final mine = producer && _mine;
    final activeFilterCount = [
      _phase,
      _category,
      if (mine) _visibility,
    ].where((value) => value != null).length;
    final currentRole = context.select<AuthViewModel, UserRole>(
      (auth) => auth.selectedRole,
    );
    final organicFeatureEnabled =
        widget.organicEnabled ??
        context.read<ProductsViewModel>().organicEnabled;
    final canBrowseOrganic =
        organicFeatureEnabled &&
        !widget.preview &&
        ownerId != null &&
        (currentRole == UserRole.buyer || currentRole == UserRole.producer);
    final showOrganicCatalog = !mine && canBrowseOrganic && _organicTab;
    final phases = mine && !readOnly ? context.watch<PhaseViewModel?>() : null;
    final pending = ownerId != null && phases?.owns(ownerId) == true
        ? phases!.pending
        : const <String, String>{};
    final embedded =
        widget.preview || ModuleRefreshScope.maybeOf(context) != null;
    return ProductScaffold(
      contentMaxWidth: 1180,
      backgroundColor: AppColors.background,
      appBar: embedded
          ? null
          : AppBar(
              title: const Text('Catálogo'),
              actions: [
                IconButton(
                  onPressed: () => _refresh(context.read<ProductsViewModel>()),
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: 'Actualizar catalogo',
                ),
              ],
            ),
      // Reserva una franja fuera del scroll para no cubrir Reintentar en moviles.
      bottomNavigationBar: producer && !readOnly && !embedded
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Align(
                  alignment: Alignment.centerRight,
                  heightFactor: 1,
                  child: FloatingActionButton.extended(
                    onPressed: () => context.go(AppRoutes.productCreate),
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.surface,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Publicar producto'),
                  ),
                ),
              ),
            )
          : null,
      body: Selector<ProductsViewModel, Object>(
        selector: (_, vm) => (
          vm.categories,
          vm.categoryError,
          vm.myProducts,
          vm.myStatus,
          vm.myError,
          vm.myPublicationSummaries,
          vm.myOrganicAvailabilities,
          vm.mySummariesLoading,
          _paging?.items,
          _paging?.loading,
          _paging?.error,
          _paging?.hasMore,
          _organicCatalog?.items,
          _organicCatalog?.loading,
          _organicCatalog?.loadingMore,
          _organicCatalog?.error,
          _organicCatalog?.hasMore,
        ),
        builder: (context, selected, child) {
          final vm = context.read<ProductsViewModel>();
          final summaries = mine && !readOnly
              ? vm.myPublicationSummaries
              : null;
          final organicAvailabilities = mine && organicFeatureEnabled
              ? vm.myOrganicAvailabilities
              : const <String, OrganicAvailability>{};
          final summariesLoading = mine && !readOnly && vm.mySummariesLoading;
          if (showOrganicCatalog && _organicCatalog == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) unawaited(_loadOrganicCatalog());
            });
          }
          // Aplicar filtros sobre la lista cargada sin modificar los datos del ViewModel.
          final status = mine
              ? vm.myStatus
              : showOrganicCatalog
              ? (_organicCatalog == null ||
                        (_organicCatalog!.loading &&
                            _organicCatalog!.items.isEmpty)
                    ? ProductsStatus.loading
                    : _organicCatalog!.error != null &&
                          _organicCatalog!.items.isEmpty
                    ? ProductsStatus.error
                    : ProductsStatus.ready)
              : _paging?.loading == true && (_paging?.items.isEmpty ?? true)
              ? ProductsStatus.loading
              : _paging?.error != null && (_paging?.items.isEmpty ?? true)
              ? ProductsStatus.error
              : _paging == null
              ? ProductsStatus.loading
              : ProductsStatus.ready;
          final loading =
              status == ProductsStatus.loading || status == ProductsStatus.idle;
          final heading = _resultIds != null
              ? 'Resultados del asistente'
              : mine
              ? 'Tus productos'
              : showOrganicCatalog
              ? 'Aprovechamiento orgánico'
              : 'Publicaciones agrícolas';
          final source = mine
              ? vm.myProducts
              : (_paging?.items ?? const <AgriculturalProduct>[]);
          if (!identical(source, _measuredProducts)) {
            _measuredProducts = source;
            _cardHeights.clear();
          }
          final ownIds = {for (final item in vm.myProducts) item.id};
          final organicOffers = showOrganicCatalog
              ? (_organicCatalog?.items ?? const <OrganicOffer>[])
                    .where((offer) => !ownIds.contains(offer.productId))
                    .where(_matchesOrganic)
                    .toList()
              : const <OrganicOffer>[];
          final products = showOrganicCatalog
              ? const <AgriculturalProduct>[]
              : source
                    .where(
                      (product) =>
                          _resultIds == null ||
                          _resultIds!.contains(product.id),
                    )
                    .where(
                      (product) => mine
                          ? product.producerId == ownerId
                          : product.isPublished &&
                                !product.isOrganic &&
                                (!producer || product.producerId != ownerId),
                    )
                    .where(
                      (p) =>
                          !mine ||
                          _visibility == null ||
                          p.isPublished == _visibility,
                    )
                    .where((p) => !mine || _matches(p))
                    .where(
                      (p) => _phase == null || _phase!.matches(p.phaseName),
                    )
                    .toList();
          return RefreshIndicator(
            onRefresh: () => _refresh(vm),
            color: AppColors.primary,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AgroUi.inset),
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  const SliverToBoxAdapter(child: SizedBox(height: 16)),
                  if (_resultIds != null)
                    SliverToBoxAdapter(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const AgroTag('Resultados del asistente'),
                          TextButton(
                            onPressed: () {
                              setState(() => _resultIds = null);
                              _paging?.removeListener(_pageChanged);
                              _paging?.dispose();
                              _paging = null;
                              unawaited(_loadPage());
                            },
                            child: const Text('Ver todo'),
                          ),
                        ],
                      ),
                    ),
                  if (producer)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: SegmentedButton<bool>(
                          expandedInsets: EdgeInsets.zero,
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: false, label: Text('Comprar')),
                            ButtonSegment(
                              value: true,
                              label: Text(
                                'Mis publicaciones',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                          selected: {mine},
                          onSelectionChanged: (values) {
                            FocusScope.of(context).unfocus();
                            setState(() {
                              _mine = values.single;
                              if (!_mine && _phase == ProductPhase.organic) {
                                _phase = null;
                              }
                            });
                            if (_mine) {
                              vm.loadMyPublications();
                              unawaited(
                                context.read<PhaseViewModel?>()?.refresh(),
                              );
                            } else if (_organicTab && canBrowseOrganic) {
                              unawaited(_loadOrganicCatalog());
                            } else {
                              unawaited(_loadPage());
                            }
                          },
                        ),
                      ),
                    ),
                  if (!mine && canBrowseOrganic)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: SegmentedButton<bool>(
                          key: const Key('buy-catalog-mode'),
                          expandedInsets: EdgeInsets.zero,
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: false,
                              label: Text('Productos'),
                            ),
                            ButtonSegment(
                              value: true,
                              label: Text(
                                'Aprovechamiento orgánico',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                          selected: {_organicTab},
                          onSelectionChanged: (values) {
                            FocusScope.of(context).unfocus();
                            setState(() => _organicTab = values.single);
                            if (_organicTab) {
                              unawaited(_loadOrganicCatalog());
                            } else {
                              unawaited(_loadPage());
                            }
                          },
                        ),
                      ),
                    ),
                  ...[
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (readOnly && mine)
                            const Text(adminCommercialWriteNotice),
                          ProductSearchField(
                            controller: _searchController,
                            account:
                                widget.preview ||
                                    readOnly ||
                                    currentRole == UserRole.admin
                                ? null
                                : ownerId,
                            scope: mine
                                ? ProductSearchScope.publications
                                : showOrganicCatalog
                                ? ProductSearchScope.organic
                                : ProductSearchScope.catalogue,
                            onChanged: _changeQuery,
                            onSubmitted: _submitQuery,
                            hint: showOrganicCatalog
                                ? 'Filtrar ofertas cargadas por nombre o zona'
                                : 'Buscar por producto o categoría',
                          ),
                          if (!showOrganicCatalog) ...[
                            const SizedBox(height: AgroUi.spaceSm),
                            Wrap(
                              spacing: AgroUi.spaceSm,
                              runSpacing: AgroUi.spaceXs,
                              children: [
                                OutlinedButton.icon(
                                  key: const Key('catalogue-categories'),
                                  onPressed: () =>
                                      _openFilters(vm, categoriesOnly: true),
                                  icon: const Icon(
                                    Icons.category_outlined,
                                    size: AgroUi.iconSmall,
                                  ),
                                  label: const Text('Categorías'),
                                ),
                                OutlinedButton.icon(
                                  key: const Key('catalogue-filters'),
                                  onPressed: () => _openFilters(vm),
                                  icon: const Icon(
                                    Icons.tune_rounded,
                                    size: AgroUi.iconSmall,
                                  ),
                                  label: Text(
                                    'Filtros${activeFilterCount > 0 ? ' · $activeFilterCount' : ''}',
                                  ),
                                ),
                              ],
                            ),
                            if (_category != null ||
                                _phase != null ||
                                (mine && _visibility != null))
                              Wrap(
                                spacing: AgroUi.spaceSm,
                                runSpacing: AgroUi.spaceXs,
                                children: [
                                  if (_category != null)
                                    InputChip(
                                      label: Text(_category!),
                                      tooltip: 'Quitar categoría',
                                      onDeleted: () => _applyFilters((
                                        category: null,
                                        phase: _phase,
                                        visibility: _visibility,
                                      )),
                                    ),
                                  if (_phase != null)
                                    InputChip(
                                      label: Text(_phase!.label),
                                      tooltip: 'Quitar fase',
                                      onDeleted: () => _applyFilters((
                                        category: _category,
                                        phase: null,
                                        visibility: _visibility,
                                      )),
                                    ),
                                  if (mine && _visibility != null)
                                    InputChip(
                                      label: Text(
                                        _visibility! ? 'Visibles' : 'Ocultos',
                                      ),
                                      tooltip: 'Quitar visibilidad',
                                      onDeleted: () => _applyFilters((
                                        category: _category,
                                        phase: _phase,
                                        visibility: null,
                                      )),
                                    ),
                                ],
                              ),
                          ],
                          if (showOrganicCatalog &&
                              _query.trim().isNotEmpty &&
                              _organicCatalog?.hasMore == true)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: AgroPanel(
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Filtro local sobre ${_organicCatalog!.items.length} ofertas cargadas. Carga más ofertas para revisar el resto.',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: _organicCatalog!.loadingMore
                                          ? null
                                          : () => _organicCatalog!.next(),
                                      child: const Text('Cargar más'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (mine && status == ProductsStatus.ready) ...[
                            // Contar productos distintos, independientemente de la lectura del aviso.
                            if (pending.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  'Requieren atención: ${pending.length}',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                            if (phases?.error != null)
                              TextButton.icon(
                                onPressed: phases!.refresh,
                                icon: const Icon(Icons.refresh),
                                label: const Text(
                                  'Reintentar consulta de propuestas',
                                ),
                              ),
                          ],
                          const SizedBox(height: 12),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: AgroUi.spaceSm,
                            runSpacing: AgroUi.spaceXs,
                            children: [
                              Text(
                                heading,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              if (status == ProductsStatus.ready)
                                Text(
                                  '${showOrganicCatalog ? organicOffers.length : products.length} ${showOrganicCatalog ? 'ofertas' : 'productos'}${!mine && (showOrganicCatalog ? _organicCatalog?.hasMore == true : _paging?.hasMore == true) ? (showOrganicCatalog ? ' cargadas' : ' cargados') : ''}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                    if (loading)
                      SliverFillRemaining(
                        child: AgroModuleLoading(
                          mine
                              ? 'Cargando tus publicaciones…'
                              : showOrganicCatalog
                              ? 'Cargando ofertas orgánicas…'
                              : 'Cargando productos…',
                        ),
                      )
                    else
                    // Alternar error, catálogo vacío o tarjetas sin exponer detalles de la base.
                    if (status == ProductsStatus.error)
                      SliverToBoxAdapter(
                        child: _State(
                          icon: Icons.cloud_off_outlined,
                          title: mine
                              ? 'No se pudieron cargar tus publicaciones'
                              : showOrganicCatalog
                              ? 'No se pudieron cargar las ofertas orgánicas'
                              : 'No se pudo cargar el catalogo',
                          text:
                              (mine
                                  ? vm.myError
                                  : showOrganicCatalog
                                  ? _organicCatalog?.errorMessage
                                  : _paging?.error) ??
                              'Intenta actualizar el catalogo de nuevo.',
                          action: FilledButton(
                            onPressed: () => _refresh(vm),
                            child: const Text('Reintentar'),
                          ),
                        ),
                      )
                    else if (showOrganicCatalog) ...[
                      if (organicOffers.isEmpty)
                        SliverToBoxAdapter(
                          child: _State(
                            icon: _query.trim().isNotEmpty
                                ? Icons.search_off_rounded
                                : Icons.compost_outlined,
                            title: _query.trim().isNotEmpty
                                ? 'No encontramos ofertas cargadas con ese filtro'
                                : 'Aún no hay ofertas orgánicas disponibles',
                            text:
                                _query.trim().isNotEmpty &&
                                    _organicCatalog?.hasMore == true
                                ? 'El filtro se aplica sobre las ofertas ya cargadas. Carga más páginas o limpia la búsqueda.'
                                : 'Cuando otros productores ofrezcan lotes en aprovechamiento orgánico aparecerán aquí.',
                            action:
                                _query.trim().isNotEmpty &&
                                    _organicCatalog?.hasMore == true
                                ? OutlinedButton(
                                    onPressed: _organicCatalog!.loadingMore
                                        ? null
                                        : () => _organicCatalog!.next(),
                                    child: const Text('Ver más ofertas'),
                                  )
                                : _query.trim().isNotEmpty
                                ? OutlinedButton(
                                    onPressed: _resetFilters,
                                    child: const Text('Restablecer filtros'),
                                  )
                                : null,
                          ),
                        )
                      else
                        SliverLayoutBuilder(
                          builder: (context, constraints) {
                            final columns = _catalogueColumns(
                              constraints.crossAxisExtent,
                              MediaQuery.textScalerOf(context),
                            );
                            final width =
                                (constraints.crossAxisExtent -
                                    (columns - 1) * 12) /
                                columns;
                            final imageHeight = width * 3 / 4;
                            final disabledCaption = readOnly
                                ? 'Solo lectura en modo productor.'
                                : null;
                            final extent = organicOffers
                                .map(
                                  (offer) => OrganicOfferCard.heightFor(
                                    context,
                                    offer,
                                    width: width,
                                    imageHeight: imageHeight,
                                    disabledCaption: disabledCaption,
                                  ),
                                )
                                .reduce((a, b) => a > b ? a : b);
                            return SliverGrid.builder(
                              itemCount: organicOffers.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                    mainAxisExtent: extent,
                                  ),
                              itemBuilder: (_, index) {
                                final offer = organicOffers[index];
                                return OrganicOfferCard(
                                  key: ValueKey(offer.productId),
                                  offer: offer,
                                  imageHeight: imageHeight,
                                  disabledCaption: disabledCaption,
                                  onConsultChat: !readOnly && canBrowseOrganic
                                      ? () => unawaited(
                                          _consultOrganicOffer(
                                            offer,
                                            organicFeatureEnabled,
                                          ),
                                        )
                                      : null,
                                );
                              },
                            );
                          },
                        ),
                      if (_organicCatalog?.hasMore == true)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: OutlinedButton(
                              onPressed: _organicCatalog?.loadingMore == true
                                  ? null
                                  : () => _organicCatalog?.next(),
                              child: Text(
                                _organicCatalog?.loadingMore == true
                                    ? 'Cargando...'
                                    : 'Ver más ofertas',
                              ),
                            ),
                          ),
                        ),
                      if (_organicCatalog?.errorMessage != null &&
                          (_organicCatalog?.items.isNotEmpty ?? false))
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(_organicCatalog!.errorMessage!),
                          ),
                        ),
                      const SliverToBoxAdapter(child: SizedBox(height: 24)),
                    ] else if (products.isEmpty)
                      SliverToBoxAdapter(
                        child: _State(
                          icon:
                              _query.isNotEmpty ||
                                  _category != null ||
                                  (mine && _visibility != null)
                              ? Icons.search_off_rounded
                              : Icons.inventory_2_outlined,
                          title: mine && vm.myPublicationsTotal == 0
                              ? 'Aun no tienes publicaciones'
                              : _query.isNotEmpty ||
                                    _category != null ||
                                    _phase != null ||
                                    (mine && _visibility != null)
                              ? 'No encontramos resultados'
                              : mine
                              ? 'Aun no tienes publicaciones'
                              : 'Aún no hay productos disponibles',
                          text: mine && vm.myPublicationsTotal > 0
                              ? 'Prueba otro nombre, categoría, fase o filtro de visibilidad.'
                              : producer
                              ? 'Publica el primer lote real cuando este listo.'
                              : 'Cuando un productor publique un lote aparecera aqui.',
                          action:
                              mine && !readOnly && vm.myPublicationsTotal == 0
                              ? FilledButton.icon(
                                  onPressed: () =>
                                      context.go(AppRoutes.productCreate),
                                  icon: const Icon(Icons.add),
                                  label: const Text(
                                    'Crear primera publicacion',
                                  ),
                                )
                              : _query.isNotEmpty ||
                                    _category != null ||
                                    _phase != null ||
                                    (mine && _visibility != null)
                              ? OutlinedButton(
                                  onPressed: _resetFilters,
                                  child: const Text('Restablecer filtros'),
                                )
                              : null,
                        ),
                      )
                    else
                      // Ajustar columnas al ancho y altura a la escala de texto, evitando huecos excesivos.
                      SliverLayoutBuilder(
                        builder: (context, constraints) {
                          final columns = _catalogueColumns(
                            constraints.crossAxisExtent,
                            MediaQuery.textScalerOf(context),
                          );
                          final width =
                              (constraints.crossAxisExtent -
                                  (columns - 1) * 12) /
                              columns;
                          final imageHeight = width * 3 / 4;
                          final layout = (
                            width,
                            imageHeight,
                            Theme.of(context).textTheme,
                            MediaQuery.textScalerOf(context),
                            Directionality.of(context),
                            mine,
                            summaries,
                            summariesLoading,
                            organicAvailabilities,
                          );
                          if (_cardLayout != layout) {
                            _cardLayout = layout;
                            _cardHeights.clear();
                          }
                          // Usar la mayor altura medida mantiene filas alineadas sin una reserva fija excesiva.
                          final extent = products
                              .map(
                                (product) => _cardHeights.putIfAbsent(
                                  product,
                                  () => ProductCard.heightFor(
                                    context,
                                    product,
                                    width: width,
                                    imageHeight: imageHeight,
                                    showVisibility: mine,
                                    summary: summaries?[product.id],
                                    summaryLoading: summariesLoading,
                                    organicAvailability:
                                        organicAvailabilities[product.id],
                                  ),
                                ),
                              )
                              .reduce((a, b) => a > b ? a : b);
                          return SliverGrid.builder(
                            itemCount: products.length,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: 12,
                                  mainAxisSpacing: 12,
                                  mainAxisExtent: extent,
                                ),
                            itemBuilder: (_, index) {
                              final product = products[index];
                              final summary = summaries?[product.id];
                              // El enlace de inventario reutiliza la pantalla
                              // existente y solo aparece con capacidad conocida.
                              final canOpenInventory =
                                  mine &&
                                  !readOnly &&
                                  inventoryEnabled &&
                                  (summary?.canMoveStock == true ||
                                      (externalSalesEnabled &&
                                          summary?.canSellExternally == true));
                              final path = widget.preview
                                  ? AppRoutes.adminPreviewProduct(product.id)
                                  : '${AppRoutes.products}/${product.id}';
                              return ProductCard(
                                key: ValueKey(product.id),
                                onProposal:
                                    pending[product.id] == null ||
                                        product.producerId != ownerId
                                    ? null
                                    : () => _openDetail(
                                        PhaseTarget.path(
                                          product.id,
                                          pending[product.id]!,
                                        ),
                                        vm,
                                        mine,
                                      ),
                                product: product,
                                imageHeight: imageHeight,
                                showVisibility: mine,
                                summary: summary,
                                summaryLoading: summariesLoading,
                                organicAvailability:
                                    organicAvailabilities[product.id],
                                onManageOrganic:
                                    mine &&
                                        !readOnly &&
                                        organicFeatureEnabled &&
                                        product.isOrganic
                                    ? () => unawaited(
                                        showOrganicOfferManagementSheet(
                                          context,
                                          product: product,
                                          organicEnabled: organicFeatureEnabled,
                                        ),
                                      )
                                    : null,
                                onTap: () => _openDetail(path, vm, mine),
                                onEdit: mine && !readOnly
                                    ? () => context.pushOnce('$path/edit')
                                    : null,
                                onClassify:
                                    mine &&
                                        !readOnly &&
                                        (widget.typesEnabled ??
                                            agriculturalTypesEnabled)
                                    ? () => unawaited(
                                        showClassifyPublicationDialog(
                                          context,
                                          product: product,
                                          enabled: widget.typesEnabled,
                                        ),
                                      )
                                    : null,
                                onInventory: canOpenInventory
                                    ? () => ProductInventoryView.openForProduct(
                                        context,
                                        product,
                                      )
                                    : null,
                              );
                            },
                          );
                        },
                      ),
                    if (!mine &&
                        !showOrganicCatalog &&
                        _paging?.hasMore == true &&
                        !loading)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: OutlinedButton(
                            onPressed: _paging?.loading == true
                                ? null
                                : () => _paging?.next(),
                            child: Text(
                              _paging?.loading == true
                                  ? 'Cargando...'
                                  : 'Ver más productos',
                            ),
                          ),
                        ),
                      ),
                    if (!mine &&
                        !showOrganicCatalog &&
                        _paging?.error != null &&
                        (_paging?.items.isNotEmpty ?? false))
                      SliverToBoxAdapter(child: Text(_paging!.error!)),
                    if (vm.categoryError != null)
                      SliverToBoxAdapter(
                        child: TextButton(
                          onPressed: () => vm.loadCategories(force: true),
                          child: Text('${vm.categoryError!} Reintentar'),
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Combina categoria exacta con busqueda por nombre o categoria, sin distinguir mayusculas.
  bool _matches(AgriculturalProduct product) {
    final q = _query.trim().toLowerCase();
    return (_category == null || product.categoryName == _category) &&
        (q.isEmpty ||
            product.name.toLowerCase().contains(q) ||
            product.categoryName.toLowerCase().contains(q));
  }

  bool _matchesOrganic(OrganicOffer offer) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return offer.name.toLowerCase().contains(q) ||
        (offer.displayZone?.toLowerCase().contains(q) ?? false);
  }
}

// Dos columnas en teléfonos habituales. Con texto grande, priorizar legibilidad.
int _catalogueColumns(double width, TextScaler scaler) =>
    ((width + 12) / (scaler.scale(136) + 12)).floor().clamp(1, 4);

/// Mensaje reutilizable de error, catalogo vacio o busqueda sin resultados.
class _State extends StatelessWidget {
  const _State({
    required this.icon,
    required this.title,
    required this.text,
    this.action,
  });
  final IconData icon;
  final String title;
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 52, horizontal: 24),
    child: Column(
      children: [
        Icon(icon, size: 48, color: AppColors.primary),
        const SizedBox(height: 14),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (action != null) ...[const SizedBox(height: 18), action!],
      ],
    ),
  );
}
