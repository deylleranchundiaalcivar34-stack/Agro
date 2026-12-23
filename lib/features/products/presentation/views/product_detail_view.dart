import '../../../../core/widgets/agro_feedback.dart';
import '../../../../core/router/navigation.dart';
// Detalle del lote y acciones disponibles para su propietario o una cuenta compradora.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_routes.dart';
import '../widgets/product_phase_section.dart';
import '../widgets/product_delete_button.dart';
import '../widgets/product_permanent_delete_button.dart';
import '../widgets/organic_recommendations.dart';
import '../widgets/product_scaffold.dart';
import '../widgets/product_photo_gallery.dart';
import '../widgets/product_share_button.dart';
import '../widgets/public_product_availability.dart';
import '../widgets/purchase_amount_format.dart';
import '../../../../core/widgets/skeleton_block.dart';
import '../../../profile/data/models/public_contact_profile.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/analytics/usage_analytics.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../../core/widgets/agro_expansion_tile.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../chat/data/repositories/contact_requests_repository.dart';
import '../../../chat/presentation/widgets/contact_producer_button.dart';
import '../../../favorites/presentation/widgets/favorite_toggle_button.dart';
import '../../../map/data/models/public_producer_location.dart';
import '../../../map/data/repositories/public_location_repository.dart';
import '../../../profile/data/repositories/public_contact_profile_repository.dart';
import '../../../profile/presentation/widgets/public_profile_avatar.dart';
import '../../../profile/presentation/views/profile_orders_view.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/phase_proposal.dart';
import '../viewmodels/organic_offers_viewmodel.dart';
import '../viewmodels/phase_viewmodel.dart';
import '../widgets/organic_offer_management_panel.dart';
import '../widgets/phase_proposal_panel.dart';
import '../widgets/product_commercial_indicators_card.dart';
import '../../data/models/product_inventory.dart';
import '../../data/models/product_inventory_history.dart';
import 'product_inventory_view.dart';
import '../widgets/direct_purchase_entry.dart';
import '../viewmodels/products_viewmodel.dart';
import '../widgets/product_status_badge.dart';
import '../widgets/commercial_guidance_panel.dart';
import '../viewmodels/product_inventory_viewmodel.dart';

/// Carga una publicacion por ID y actualiza su lectura al regresar de la edicion.
class ProductDetailView extends StatefulWidget {
  const ProductDetailView({
    super.key,
    required this.productId,
    this.proposalId,
    this.phaseTarget,
    this.preview = false,
    this.producerLocation,
    this.producerAvatar,
    this.typesEnabled,
    this.organicEnabled,
  });
  final String productId;
  final String? proposalId;
  final PhaseTarget? phaseTarget;
  final bool preview;
  // Permite controlar las consultas publicas al verificar el detalle de productos.
  final Future<PublicProducerLocation?>? producerLocation;
  final Future<String?>? producerAvatar;
  final bool? typesEnabled;
  final bool? organicEnabled;
  @override
  State<ProductDetailView> createState() => _ProductDetailViewState();
}

/// Carga el detalle y lo actualiza tras cambios confirmados.
class _ProductDetailViewState extends State<ProductDetailView> {
  // La misma Future se conserva entre reconstrucciones para no repetir consultas involuntarias.
  late Future<AgriculturalProduct?> _product;
  @override
  void didUpdateWidget(covariant ProductDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.productId != oldWidget.productId ||
        widget.proposalId != oldWidget.proposalId) {
      final model = context.read<ProductsViewModel>();
      _product = widget.preview
          ? model.getPublishedProduct(widget.productId)
          : _loadViewedProduct(model);
    }
  }

  @override
  void initState() {
    super.initState();
    final model = context.read<ProductsViewModel>();
    _product = widget.preview
        ? model.getPublishedProduct(widget.productId)
        : _loadViewedProduct(model);
  }

  Future<AgriculturalProduct?> _loadViewedProduct(
    ProductsViewModel model,
  ) async {
    final product = await model.getProduct(widget.productId);
    if (!mounted || product == null) return product;
    if (ModalRoute.isCurrentOf(context) != false) {
      context.read<UsageAnalytics?>()?.record(UsageEvent.productView);
    }
    final currentUserId = context.read<AuthViewModel?>()?.currentUser?.id;
    final isBuyerView =
        currentUserId != null && currentUserId != product.producerId;
    if (isBuyerView &&
        product.isPublished &&
        !product.isOrganic &&
        product.realHarvestDate == null) {
      final realDate = await model.readPublicRealHarvestDate(product.id);
      if (mounted && realDate != null) {
        return product.withRealHarvestDate(realDate);
      }
    }
    return product;
  }

  @override
  Widget build(BuildContext context) => ProductScaffold(
    backgroundColor: AppColors.background,
    appBar: widget.preview
        ? null
        : const AgroPageAppBar(title: 'Detalle del producto'),
    body: FutureBuilder<AgriculturalProduct?>(
      future: _product,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) => SizedBox(
                    height: ProductPhotoGallery.heightFor(
                      context,
                      constraints.maxWidth,
                      compact: true,
                    ),
                    child: const SkeletonBlock(),
                  ),
                ),
                const SizedBox(height: 12),
                const SkeletonBlock(height: 28),
                const SizedBox(height: 8),
                const SkeletonBlock(height: 20),
                const SizedBox(height: 12),
                const SkeletonBlock(height: 72),
              ],
            ),
          );
        }
        final product = snapshot.data;
        if (snapshot.hasError || product == null) {
          // Una publicación retirada aún puede tener una conversación aceptada.
          final account = widget.preview
              ? null
              : context.select<AuthViewModel, String?>((auth) {
                  if (auth.isAdminProducerMode ||
                      (auth.selectedRole != UserRole.buyer &&
                          auth.selectedRole != UserRole.producer)) {
                    return null;
                  }
                  return auth.currentUser?.id;
                });
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.storefront_outlined,
                  size: 48,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(height: 16),
                Text(
                  snapshot.hasError
                      ? 'No se pudo cargar el producto.'
                      : 'Este producto no está disponible.',
                ),
                if (snapshot.hasError)
                  TextButton.icon(
                    onPressed: () => setState(() {
                      final model = context.read<ProductsViewModel>();
                      _product = widget.preview
                          ? model.getPublishedProduct(widget.productId)
                          : _loadViewedProduct(model);
                    }),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Reintentar'),
                  ),
                if (!widget.preview)
                  DirectPurchaseEntry(productId: widget.productId),
                if (account != null)
                  ContactProducerButton(
                    repository: context.read<ContactRequestsRepository?>(),
                    key: ValueKey((account, widget.productId)),
                    account: account,
                    productId: widget.productId,
                  ),
              ],
            ),
          );
        }
        return _Detail(
          product: product,
          proposalId: widget.proposalId,
          phaseTarget: widget.phaseTarget,
          typesEnabled: widget.typesEnabled,
          organicEnabled: widget.organicEnabled,
          reload: () {
            context.read<PhaseViewModel?>()?.refresh();
            setState(() {
              _product = context.read<ProductsViewModel>().getProduct(
                product.id,
              );
            });
          },
          preview: widget.preview,
          producerLocation: widget.producerLocation,
          producerAvatar: widget.producerAvatar,
          // La fase confirmada actualiza el detalle sin otra consulta.
          onPhaseChanged: (updated) {
            context.read<PhaseViewModel?>()?.refresh();
            setState(() {
              _product = Future.value(updated);
            });
            ScaffoldMessenger.of(context).showAgroSnackBar(
              SnackBar(
                content: Text('Producto actualizado a ${updated.phaseName}'),
              ),
            );
          },
          onQuantity: () => _editQuantity(product.id),
          onVisibilityChanged: (updated) => setState(() {
            _product = Future.value(updated);
          }),
          onEdit: () async {
            await context.pushOnce<bool>(
              '${AppRoutes.products}/${product.id}/edit?information=1',
            );
            if (!context.mounted) return;
            setState(() {
              _product = context.read<ProductsViewModel>().getProduct(
                widget.productId,
              );
            });
          },
        );
      },
    ),
  );

  /// Abre la edicion reducida y vuelve a consultar el producto al regresar.
  Future<void> _editQuantity(String productId) async {
    await context.pushOnce<bool>(
      '${AppRoutes.products}/$productId/edit?quantity=1',
    );
    if (!mounted) return;
    setState(() {
      _product = context.read<ProductsViewModel>().getProduct(widget.productId);
    });
  }
}

/// Contenido del detalle, informacion del productor y acciones disponibles.
class _Detail extends StatefulWidget {
  const _Detail({
    required this.product,
    required this.proposalId,
    required this.phaseTarget,
    required this.reload,
    required this.onEdit,
    required this.onQuantity,
    required this.onPhaseChanged,
    required this.onVisibilityChanged,
    required this.preview,
    this.producerLocation,
    this.producerAvatar,
    this.typesEnabled,
    this.organicEnabled,
  });
  final Future<PublicProducerLocation?>? producerLocation;
  final Future<String?>? producerAvatar;
  final ValueChanged<AgriculturalProduct> onPhaseChanged;
  final String? proposalId;
  final PhaseTarget? phaseTarget;
  final VoidCallback reload;
  final ValueChanged<AgriculturalProduct> onVisibilityChanged;
  final bool preview;
  final VoidCallback onEdit;
  final VoidCallback onQuantity;
  final AgriculturalProduct product;
  final bool? typesEnabled;
  final bool? organicEnabled;

  @override
  State<_Detail> createState() => _DetailState();
}

/// Compone la informacion y acciones disponibles para el producto.
class _DetailState extends State<_Detail> {
  String? _latchedProposalId;
  OrganicOfferDetailViewModel? _organicVm;
  final _recommendationsKey = GlobalKey();

  void _syncOrganicVm() {
    final vm = context.read<ProductsViewModel>();
    final auth = context.read<AuthViewModel>();
    final enabled = widget.organicEnabled ?? vm.organicEnabled;
    final readOnly = widget.preview || auth.isAdminProducerMode;
    final canManage =
        auth.currentUser?.id == widget.product.producerId &&
        auth.selectedRole == UserRole.producer &&
        !readOnly;
    final shouldLoad = enabled && canManage && widget.product.isOrganic;
    if (!shouldLoad) {
      _organicVm?.dispose();
      _organicVm = null;
      return;
    }
    if (_organicVm?.productId == widget.product.id &&
        _organicVm?.ownerId == widget.product.producerId &&
        _organicVm?.isEnabled == enabled) {
      return;
    }
    _organicVm?.dispose();
    _organicVm = vm.createOrganicDetailViewModel(
      widget.product,
      enabledOverride: enabled,
    )..load();
  }

  @override
  void initState() {
    super.initState();
    _syncOrganicVm();
  }

  @override
  void didUpdateWidget(covariant _Detail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.product.id != oldWidget.product.id ||
        widget.product.phaseId != oldWidget.product.phaseId ||
        widget.proposalId != oldWidget.proposalId) {
      _latchedProposalId = widget.proposalId;
    }
    if (widget.product.id != oldWidget.product.id ||
        widget.product.phaseId != oldWidget.product.phaseId ||
        widget.organicEnabled != oldWidget.organicEnabled ||
        widget.preview != oldWidget.preview) {
      _syncOrganicVm();
    }
  }

  @override
  void dispose() {
    _organicVm?.dispose();
    super.dispose();
  }

  late final Future<PublicProducerLocation?> _producerLocation =
      widget.producerLocation ??
      PublicLocationRepository(supabaseService: SupabaseService())
          .getPublishedForProducer(widget.product.producerId);
  late final Future<PublicContactProfile?> _producerProfile = widget.preview
      ? Future.value(null)
      : widget.producerAvatar != null
      ? widget.producerAvatar!.then(
          (avatar) => PublicContactProfile(
            userId: widget.product.producerId,
            displayName: '',
            avatarUrl: avatar,
          ),
        )
      : PublicContactProfileRepository(supabaseService: SupabaseService())
            .getMany([widget.product.producerId])
            .then((profiles) => profiles[widget.product.producerId]);

  @override
  Widget build(BuildContext context) {
    final role = context.select<AuthViewModel, UserRole>(
      (auth) => auth.selectedRole,
    );
    final userId = context.select<AuthViewModel, String?>(
      (auth) => auth.currentUser?.id,
    );
    final producerPreview = context.select<AuthViewModel, bool>(
      (auth) => auth.isAdminProducerMode,
    );
    final readOnly = widget.preview || producerPreview;
    final product = widget.product;
    // La interfaz distingue al propietario; el servicio y RLS siguen controlando las escrituras.
    final owner = userId == product.producerId;
    final canManage = owner && role == UserRole.producer && !readOnly;
    final vm = context.read<ProductsViewModel>();
    final commercial = product.isDirectSale || product.isAlternativeChannels;
    final inventory = canManage && commercial ? vm.inventoryFor(product) : null;
    final phases = canManage ? context.watch<PhaseViewModel?>() : null;
    final pendingProposal = phases?.pending[product.id];
    if (widget.proposalId == null &&
        pendingProposal != null &&
        _latchedProposalId != pendingProposal) {
      _latchedProposalId = pendingProposal;
    }
    final proposal = widget.proposalId ?? pendingProposal ?? _latchedProposalId;
    Widget review() {
      final stock = inventory?.stock;
      final effectiveProduct = stock == null
          ? product
          : product.withQuantity(stock.quantity, unit: stock.unit);
      return PhaseProposalPanel(
        key: ValueKey((
          product.id,
          proposal,
          widget.phaseTarget?.notificationId,
        )),
        product: effectiveProduct,
        proposalId: proposal!,
        target: widget.phaseTarget,
        inventoryNotice: inventory == null ? null : _phaseNotice(inventory),
        reload: () {
          setState(() => _latchedProposalId = null);
          widget.reload();
        },
        onChanged: (updated) {
          _latchedProposalId = null;
          widget.onPhaseChanged(updated);
        },
      );
    }

    final canReadContact =
        !readOnly &&
        !owner &&
        userId != null &&
        (role == UserRole.buyer || role == UserRole.producer);
    final isManaging = context.select<ProductsViewModel, bool>(
      (state) => state.isSubmitting,
    );

    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverList.list(
                  children: [
                    // Mostrar la propuesta enlazada primero, únicamente en el detalle de su titular.
                    if (proposal != null &&
                        phases?.owns(product.producerId) == true)
                      if (inventory == null)
                        review()
                      else
                        ListenableBuilder(
                          listenable: inventory,
                          builder: (_, _) => review(),
                        ),
                    ProductPhotoGallery(
                      compact: true,
                      images: product.fotografias.isNotEmpty
                          ? product.fotografias
                          : [?product.imagenUrl],
                      topAction: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!widget.preview)
                            Material(
                              color: AppColors.surface.withValues(alpha: .96),
                              shape: const CircleBorder(),
                              child: ProductShareButton(product: product),
                            ),
                          if (!readOnly && !owner)
                            Material(
                              color: AppColors.surface.withValues(alpha: .96),
                              shape: const CircleBorder(),
                              elevation: 2,
                              child: FavoriteToggleButton(product: product),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _ProductHeading(
                      product: product,
                      showVisibility: canManage,
                    ),
                    const SizedBox(height: 12),
                    _producerCard(readOnly),
                    if (product.description?.trim().isNotEmpty == true) ...[
                      const SizedBox(height: 12),
                      AgroPanel(
                        padding: const EdgeInsets.all(12),
                        child: AgroExpansionTile(
                          key: PageStorageKey((
                            'product-description',
                            product.id,
                          )),
                          title: const Text('Descripción'),
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: SelectableText(
                                key: PageStorageKey((
                                  'product-description-text',
                                  product.id,
                                )),
                                product.description!.trim(),
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(height: 1.4),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    _ProductFacts(product: product),
                    // El inventario conserva su saldo y operaciones.
                    if (canManage && !readOnly) ...[
                      const SizedBox(height: 12),
                      CommercialGuidancePanel(product: product),
                    ],
                    if (canManage) ...[
                      const SizedBox(height: 16),
                      if (inventory != null)
                        ProductInventoryView(
                          key: ValueKey((product.id, product.producerId)),
                          productName: product.name,
                          ownerId: product.producerId,
                          phaseName: product.phaseName,
                          model: inventory,
                          embedded: true,
                          enabled: true,
                          onLegacyQuantity: widget.onQuantity,
                          historyBuilder:
                              ProductInventoryView.historyForProduct(
                                vm,
                                product,
                                inventory: inventory,
                              ),
                          salesHistoryBuilder:
                              ProductInventoryView.historyForProduct(
                                vm,
                                product,
                                inventory: inventory,
                                filter: InventoryHistoryFilter.externalSales,
                              ),
                          ordersBuilder: (_) =>
                              ProfileOrdersView(productId: product.id),
                        )
                      else
                        _NonCommercialInventory(
                          product: product,
                          onQuantity: widget.onQuantity,
                          historyBuilder: product.isOrganic
                              ? ProductInventoryView.historyForProduct(
                                  vm,
                                  product,
                                )
                              : null,
                        ),
                    ],
                    if (canManage &&
                        _organicVm != null &&
                        product.isOrganic) ...[
                      const SizedBox(height: 16),
                      OrganicOfferManagementPanel(
                        product: product,
                        viewModel: _organicVm!,
                        onShowRecommendations: () {
                          final target = _recommendationsKey.currentContext;
                          if (target != null) {
                            Scrollable.ensureVisible(
                              target,
                              duration: const Duration(milliseconds: 280),
                            );
                          }
                        },
                      ),
                    ],
                    const SizedBox(height: 18),
                    if (canManage &&
                        (widget.typesEnabled ?? agriculturalTypesEnabled)) ...[
                      ProductCommercialIndicatorsCard(
                        product: product,
                        enabled: widget.typesEnabled,
                        onUpdated: widget.reload,
                      ),
                      const SizedBox(height: 18),
                    ],
                    // Las recomendaciones y transiciones respetan la fase del producto.
                    if (product.isOrganic)
                      OrganicRecommendations(
                        key: _recommendationsKey,
                        categoryId: product.categoryId,
                      ),
                    if (canManage)
                      if (inventory == null)
                        ProductPhaseSection(
                          product: product,
                          onChanged: widget.onPhaseChanged,
                        )
                      else
                        ListenableBuilder(
                          listenable: inventory,
                          builder: (_, _) => _commercialPhaseSection(inventory),
                        ),
                    if (canManage) ...[
                      const SizedBox(height: 16),
                      _OwnerActions(
                        product: product,
                        isSubmitting: isManaging,
                        onEdit: widget.onEdit,
                        inventory: inventory,
                        onVisibilityChanged: () => widget.onVisibilityChanged(
                          product.withVisibility(!product.isPublished),
                        ),
                      ),
                    ] else if (readOnly) ...[
                      const SizedBox(height: 16),
                      const _Notice(text: adminCommercialWriteNotice),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        if (canReadContact)
          Material(
            color: AppColors.surface,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DirectPurchaseEntry(
                      productId: product.id,
                      product: product,
                    ),
                    const SizedBox(height: 8),
                    ContactProducerButton(
                      secondary: true,
                      repository: context.read<ContactRequestsRepository?>(),
                      key: ValueKey((userId, product.id)),
                      account: userId,
                      productId: product.id,
                      product: product,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _producerCard(bool readOnly) => FutureBuilder<PublicProducerLocation?>(
    future: _producerLocation,
    builder: (context, snapshot) => FutureBuilder<PublicContactProfile?>(
      future: _producerProfile,
      builder: (context, avatarSnapshot) => _ProducerCard(
        location: snapshot.data,
        avatarUrl: avatarSnapshot.data?.avatarUrl,
        publicName: avatarSnapshot.data?.displayName,
        failed: snapshot.hasError || avatarSnapshot.hasError,
        loading:
            snapshot.connectionState != ConnectionState.done ||
            avatarSnapshot.connectionState != ConnectionState.done,
        onTap: readOnly || snapshot.data == null
            ? null
            : () => context.pushOnce(
                AppRoutes.publicProducerProfile.replaceFirst(
                  ':producerId',
                  widget.product.producerId,
                ),
              ),
      ),
    ),
  );

  String? _phaseNotice(ProductInventoryViewModel inventory) {
    final stock = inventory.stock;
    final String? notice;
    if (inventory.pending != null || inventory.submitting) {
      notice = 'Resuelve el movimiento pendiente antes de cambiar la fase.';
    } else if ((stock?.reserved ?? 0) > 0) {
      notice = 'Resuelve los pedidos con reservas antes de cambiar la fase.';
    } else if (stock?.movements?.reason == 'inventario_no_conciliado') {
      notice = inventoryReasonMessage('inventario_no_conciliado');
    } else if (inventory.loading || (stock == null && !inventory.unavailable)) {
      notice = inventory.loading
          ? 'Consultando saldo para el cambio de fase…'
          : 'Actualiza el inventario antes de cambiar la fase.';
    } else {
      notice = null;
    }
    return notice;
  }

  Widget _commercialPhaseSection(ProductInventoryViewModel inventory) {
    final stock = inventory.stock;
    final product = widget.product;
    return ProductPhaseSection(
      product: stock == null
          ? product
          : product.withQuantity(stock.quantity, unit: stock.unit),
      onChanged: widget.onPhaseChanged,
      incorporated: stock?.incorporated != false,
      inventoryNotice: _phaseNotice(inventory),
    );
  }
}

/// Preventa y destino orgánico conservan su cantidad sin mostrar saldo de venta.
class _NonCommercialInventory extends StatelessWidget {
  const _NonCommercialInventory({
    required this.product,
    required this.onQuantity,
    this.historyBuilder,
  });

  final AgriculturalProduct product;
  final VoidCallback onQuantity;
  final WidgetBuilder? historyBuilder;

  @override
  Widget build(BuildContext context) => AgroPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Inventario', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        if (product.isPresale) ...[
          Text('Cosecha estimada: ${product.quantityWithUnit}'),
          const Text('El saldo físico se registra al pasar a Venta directa.'),
          TextButton(
            onPressed: onQuantity,
            child: const Text('Editar estimación'),
          ),
        ] else if (product.isOrganic)
          Text('No comercializable: ${product.quantityWithUnit}')
        else
          const Text('Saldo no disponible para esta fase.'),
        if (product.isPresale || product.isOrganic)
          Wrap(
            spacing: 8,
            children: [
              if (historyBuilder case final history?)
                TextButton.icon(
                  onPressed: () => pushPageOnce<void>(
                    context,
                    AgroPageRoute(builder: history),
                  ),
                  icon: const Icon(Icons.history),
                  label: const Text('Historial'),
                ),
              TextButton.icon(
                onPressed: () => pushPageOnce<void>(
                  context,
                  AgroPageRoute(
                    builder: (_) => ProfileOrdersView(productId: product.id),
                  ),
                ),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Pedidos asociados'),
              ),
            ],
          ),
      ],
    ),
  );
}

/// Resumen comercial del lote; el saldo reservable se valida en las acciones existentes.
class _ProductHeading extends StatelessWidget {
  const _ProductHeading({required this.product, required this.showVisibility});
  final AgriculturalProduct product;
  final bool showVisibility;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final lotLabel = product.isOrganic
        ? 'Para aprovechamiento'
        : product.isPresale
        ? 'Cosecha estimada'
        : 'Lote anunciado';
    final notice = product.isPresale
        ? 'Cosecha futura; no disponible de inmediato.'
        : product.isOrganic
        ? product.phaseNotice
        : product.isAlternativeChannels
        ? 'Aptitud de uso y disponibilidad por confirmar; no acredita una reserva.'
        : publicProductAvailabilityNotice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            product.name,
            style: text.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ProductStatusBadge(
              showVisibility
                  ? '${product.phaseName} · ${product.isPublished ? 'Visible' : 'Oculta'}'
                  : product.phaseName,
              multiline: true,
            ),
            Text(
              product.categoryName,
              style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
        if (!product.isOrganic) ...[
          const SizedBox(height: 8),
          Text(
            '\$${formatPurchaseAmount(product.unitPrice.toStringAsFixed(4))}${product.unit == null ? '' : '/${product.unit!.symbol}'}',
            style: text.headlineSmall?.copyWith(
              color: AppColors.primaryDark,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (product.unit == null)
            Text('Unidad sin registrar', style: text.bodySmall),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              lotLabel,
              style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
            ),
            Text(
              product.quantityWithUnit,
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        if (product.isPresale && product.harvestLabel != null) ...[
          const SizedBox(height: 4),
          Text(
            'Fecha estimada: ${product.harvestLabel}',
            style: text.bodySmall,
          ),
        ],
        const SizedBox(height: 6),
        Text(
          notice,
          style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// Fechas y alcance se consultan de forma progresiva, sin repetir el precio.
class _ProductFacts extends StatelessWidget {
  const _ProductFacts({required this.product});
  final AgriculturalProduct product;

  @override
  Widget build(BuildContext context) => AgroPanel(
    padding: const EdgeInsets.all(12),
    child: AgroExpansionTile(
      key: PageStorageKey(('product-facts', product.id, product.phaseName)),
      title: const Text('Detalles del lote'),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(product.phaseNotice),
            if (product.isPresale)
              const Text(
                'Estimación de cosecha; no confirma existencias físicas.',
              ),
            if (!product.isOrganic) const Text(publicProductAvailabilityNotice),
            if (product.estimatedHarvestDate != null && !product.isOrganic)
              _FactRow(
                icon: Icons.calendar_month_outlined,
                label: 'Fecha estimada de cosecha',
                value: product.harvestLabel!,
              ),
            if (product.realHarvestDate != null && !product.isOrganic)
              _FactRow(
                icon: Icons.event_available_outlined,
                label: 'Cosecha real confirmada',
                value:
                    '${product.realHarvestDate!.day.toString().padLeft(2, '0')}/${product.realHarvestDate!.month.toString().padLeft(2, '0')}/${product.realHarvestDate!.year}',
              ),
          ],
        ),
      ],
    ),
  );
}

class _FactRow extends StatelessWidget {
  const _FactRow({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      children: [
        Icon(icon, size: 20, color: AppColors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.bodySmall),
              Text(value, style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Ficha pública: el perfil mantiene la autorización de publicaciones y recorridos.
class _ProducerCard extends StatelessWidget {
  const _ProducerCard({
    required this.location,
    required this.avatarUrl,
    required this.publicName,
    required this.failed,
    required this.loading,
    required this.onTap,
  });
  final PublicProducerLocation? location;
  final String? avatarUrl, publicName;
  final bool failed, loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final alias = publicName?.trim().isNotEmpty == true
        ? publicName!.trim()
        : location?.alias ?? 'Productor de AGRO+';
    final initial = alias.trim().isEmpty ? 'P' : alias.trim()[0].toUpperCase();
    final text = Theme.of(context).textTheme;
    return AgroPanel(
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(
        children: [
          PublicProfileAvatar(
            radius: 22,
            initial: initial,
            imageUrl: avatarUrl,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Productor',
                  style: text.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                Text(
                  loading ? 'Cargando productor…' : alias,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                if (location != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${location!.placeName} · zona pública aproximada',
                    style: text.bodySmall,
                  ),
                ] else if (!loading)
                  Text(
                    failed
                        ? 'Información pública no disponible'
                        : 'Ubicación no publicada',
                    style: text.bodySmall,
                  ),
                if (onTap != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Ver perfil y recorridos públicos',
                    style: text.labelMedium?.copyWith(
                      color: AppColors.primaryDark,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, color: AppColors.primary),
          ],
        ],
      ),
    );
  }
}

/// Agrupa las acciones de gestion del productor propietario.
class _OwnerActions extends StatelessWidget {
  const _OwnerActions({
    required this.product,
    required this.isSubmitting,
    required this.onEdit,
    required this.onVisibilityChanged,
    required this.inventory,
  });
  final AgriculturalProduct product;
  final bool isSubmitting;
  final VoidCallback onEdit;
  final VoidCallback onVisibilityChanged;
  final ProductInventoryViewModel? inventory;

  @override
  Widget build(BuildContext context) => AgroPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: isSubmitting ? null : onEdit,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Editar información'),
        ),
        const Divider(),
        Text('Visibilidad', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (product.isOrganic)
          const Text('Fuera del catálogo de ventas.')
        else
          ProductDeleteButton(product: product, onDeleted: onVisibilityChanged),
        if (inventory case final model?)
          ListenableBuilder(
            listenable: model,
            builder: (context, _) {
              if (model.stock?.incorporated == true) {
                return const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'El historial de inventario protege esta publicación del borrado definitivo.',
                  ),
                );
              }
              return model.stock?.incorporated == false
                  ? _permanentDelete(context)
                  : const SizedBox.shrink();
            },
          )
        else if (product.isPresale)
          _permanentDelete(context),
      ],
    ),
  );

  // El borrado definitivo conserva sus comprobaciones y confirmación del servidor.
  Widget _permanentDelete(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: ProductPermanentDeleteButton(
      product: product,
      busy: isSubmitting,
      onConfirmed: (name) => context
          .read<ProductsViewModel>()
          .permanentlyDeleteProduct(product.id, name),
      errorMessage: () => context.read<ProductsViewModel>().errorMessage,
      onDeleted: () => context.go(AppRoutes.products),
    ),
  );
}

/// Aviso contextual para el propietario o cuentas sin acceso al registro de interes.
class _Notice extends StatelessWidget {
  const _Notice({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.primarySurface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        const Icon(Icons.info_outline_rounded, color: AppColors.primary),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
