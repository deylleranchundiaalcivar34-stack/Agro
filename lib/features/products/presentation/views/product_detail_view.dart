// Detalle del lote y acciones disponibles para su propietario o una cuenta compradora.

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_routes.dart';
import '../widgets/product_delete_button.dart';
import '../widgets/product_permanent_delete_button.dart';
import '../widgets/product_phase_section.dart';
import '../widgets/organic_recommendations.dart';
import '../widgets/product_scaffold.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../chat/presentation/widgets/contact_producer_button.dart';
import '../../../favorites/presentation/widgets/favorite_toggle_button.dart';
import '../../../map/data/models/public_producer_location.dart';
import '../../../map/data/repositories/public_location_repository.dart';
import '../../../profile/data/repositories/public_contact_profile_repository.dart';
import '../../../profile/presentation/widgets/public_profile_avatar.dart';
import '../../../../core/widgets/skeleton_block.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/product_inventory.dart';
import 'product_inventory_view.dart';
import 'product_inventory_history_view.dart';
import '../widgets/direct_purchase_entry.dart';
import '../viewmodels/products_viewmodel.dart';

/// Carga una publicacion por ID y actualiza su lectura al regresar de la edicion.
class ProductDetailView extends StatefulWidget {
  const ProductDetailView({
    super.key,
    required this.productId,
    this.producerLocation,
    this.producerAvatar,
  });
  final String productId;
  // Permite controlar las consultas publicas al verificar el detalle de productos.
  final Future<PublicProducerLocation?>? producerLocation;
  final Future<String?>? producerAvatar;
  @override
  State<ProductDetailView> createState() => _ProductDetailViewState();
}

/// Carga el detalle y lo actualiza tras cambios confirmados.
class _ProductDetailViewState extends State<ProductDetailView> {
  // La misma Future se conserva entre reconstrucciones para no repetir consultas involuntarias.
  late Future<AgriculturalProduct?> _product;
  @override
  void initState() {
    super.initState();
    _product = context.read<ProductsViewModel>().getProduct(widget.productId);
  }

  @override
  Widget build(BuildContext context) => ProductScaffold(
    backgroundColor: AppColors.background,
    appBar: const AgroPageAppBar(title: 'Detalle del producto'),
    body: FutureBuilder<AgriculturalProduct?>(
      future: _product,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          );
        }
        final product = snapshot.data;
        if (snapshot.hasError || product == null) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Este lote no esta disponible.'),
                DirectPurchaseEntry(productId: widget.productId),
              ],
            ),
          );
        }
        return _Detail(
          product: product,
          producerLocation: widget.producerLocation,
          producerAvatar: widget.producerAvatar,
          // La fase confirmada actualiza el detalle sin otra consulta.
          onPhaseChanged: (updated) {
            setState(() {
              _product = Future.value(updated);
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Producto actualizado a ${updated.phaseName}'),
              ),
            );
          },
          onQuantity: () => _editQuantity(product.id),
          onInventory: () => _openInventory(product),
          onEdit: () async {
            await context.push<bool>(
              '${AppRoutes.products}/${product.id}/edit',
            );
            if (!context.mounted) return;
            setState(
              () => _product = context.read<ProductsViewModel>().getProduct(
                widget.productId,
              ),
            );
          },
        );
      },
    ),
  );

  /// Abre el inventario desde la publicación propia y refresca el catálogo al volver.
  Future<void> _openInventory(AgriculturalProduct product) async {
    final vm = context.read<ProductsViewModel>();
    final inventory = vm.inventoryFor(product.id, phaseName: product.phaseName);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ProductInventoryView(
          productName: product.name,
          phaseName: product.phaseName,
          ownerId: product.producerId,
          model: inventory,
          historyBuilder: (_) => ProductInventoryHistoryView(
            productName: product.name,
            phaseName: product.phaseName,
            ownerId: product.producerId,
            createModel: () => vm.inventoryHistoryFor(product.id),
            inventory: inventory,
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (inventory.changed) await vm.refreshInventoryProducts();
    if (mounted) {
      setState(() => _product = vm.getProduct(widget.productId));
    }
  }

  /// Abre la edicion reducida y vuelve a consultar el producto al regresar.
  Future<void> _editQuantity(String productId) async {
    await context.push<bool>(
      '${AppRoutes.products}/$productId/edit?quantity=1',
    );
    if (!mounted) return;
    setState(
      () => _product = context.read<ProductsViewModel>().getProduct(
        widget.productId,
      ),
    );
  }
}

/// Contenido del detalle, informacion del productor y acciones disponibles.
class _Detail extends StatefulWidget {
  const _Detail({
    required this.product,
    required this.onEdit,
    required this.onQuantity,
    required this.onPhaseChanged,
    required this.onInventory,
    this.producerLocation,
    this.producerAvatar,
  });
  final Future<PublicProducerLocation?>? producerLocation;
  final Future<String?>? producerAvatar;
  final ValueChanged<AgriculturalProduct> onPhaseChanged;
  final VoidCallback onInventory;
  final VoidCallback onEdit;
  final VoidCallback onQuantity;
  final AgriculturalProduct product;

  @override
  State<_Detail> createState() => _DetailState();
}

/// Compone la informacion y acciones disponibles para el producto.
class _DetailState extends State<_Detail> {
  Future<ProductInventory>? _inventory;

  // Una fase o cantidad nueva puede cambiar la incorporación y sus acciones.
  @override
  void didUpdateWidget(covariant _Detail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.product != widget.product) _inventory = null;
  }

  late final Future<PublicProducerLocation?> _producerLocation =
      widget.producerLocation ??
      PublicLocationRepository(supabaseService: SupabaseService())
          .getPublishedForProducer(widget.product.producerId);
  late final Future<String?> _producerAvatar =
      widget.producerAvatar ??
      PublicContactProfileRepository(supabaseService: SupabaseService())
          .getMany([widget.product.producerId])
          .then((profiles) => profiles[widget.product.producerId]?.avatarUrl);

  @override
  Widget build(BuildContext context) {
    final role = context.select<AuthViewModel, UserRole>(
      (auth) => auth.selectedRole,
    );
    final userId = context.select<AuthViewModel, String?>(
      (auth) => auth.currentUser?.id,
    );
    final readOnly = context.select<AuthViewModel, bool>(
      (auth) => auth.isAdminProducerMode,
    );
    final product = widget.product;
    // La interfaz distingue al propietario; el servicio y RLS siguen controlando las escrituras.
    final owner = userId == product.producerId;
    final manageInventory =
        inventoryEnabled && owner && role == UserRole.producer && !readOnly;
    if (manageInventory) {
      _inventory ??= context.read<ProductsViewModel>().readInventory(
        product.id,
      );
    }
    final canContact =
        !owner &&
        (role == UserRole.buyer || role == UserRole.producer) &&
        product.isPublished &&
        product.availableQuantity > 0;
    final isManaging = context.select<ProductsViewModel, bool>(
      (state) => state.isSubmitting,
    );

    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 114),
                sliver: SliverList.list(
                  children: [
                    _ProductGallery(product: product, isOwner: owner),
                    const SizedBox(height: 22),
                    _ProductHeading(product: product),
                    const SizedBox(height: 18),
                    _ProductFacts(product: product),
                    // Las recomendaciones y transiciones respetan la fase del producto.
                    if (product.isOrganic)
                      OrganicRecommendations(
                        key: ValueKey(product.id),
                        categoryId: product.categoryId,
                      ),
                    if (manageInventory)
                      FutureBuilder<ProductInventory>(
                        future: _inventory,
                        builder: (context, snapshot) => ProductPhaseSection(
                          product: product,
                          onChanged: widget.onPhaseChanged,
                          incorporated: snapshot.data?.incorporated == true,
                          inventoryNotice: snapshot.data == null
                              ? 'Consulta Inventario antes de cambiar la fase.'
                              : null,
                        ),
                      )
                    else
                      ProductPhaseSection(
                        product: product,
                        onChanged: widget.onPhaseChanged,
                      ),
                    const SizedBox(height: 18),
                    FutureBuilder<PublicProducerLocation?>(
                      future: _producerLocation,
                      builder: (context, snapshot) => FutureBuilder<String?>(
                        future: _producerAvatar,
                        builder: (context, avatarSnapshot) => _ProducerCard(
                          location: snapshot.data,
                          avatarUrl: avatarSnapshot.data,
                          loading:
                              snapshot.connectionState != ConnectionState.done,
                          onTap: snapshot.data == null
                              ? null
                              : () => context.push(
                                  AppRoutes.publicProducerProfile.replaceFirst(
                                    ':producerId',
                                    product.producerId,
                                  ),
                                ),
                        ),
                      ),
                    ),
                    if (owner && role == UserRole.producer) ...[
                      const SizedBox(height: 18),
                      _OwnerActions(
                        product: product,
                        isSubmitting: isManaging,
                        onEdit: widget.onEdit,
                        onQuantity: widget.onQuantity,
                        inventory: manageInventory ? _inventory : null,
                        onInventory: manageInventory
                            ? widget.onInventory
                            : null,
                      ),
                    ] else if (readOnly) ...[
                      const SizedBox(height: 18),
                      const _Notice(text: adminCommercialWriteNotice),
                    ] else if (!canContact) ...[
                      const SizedBox(height: 18),
                      const _Notice(
                        text: 'Esta publicación no tiene unidades disponibles para consulta en este momento.',
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        DirectPurchaseEntry(productId: product.id, product: product),
        if (canContact) _ContactFooter(product: product),
      ],
    );
  }
}

/// Presenta las fotografias y la accion de favoritos.
class _ProductGallery extends StatelessWidget {
  const _ProductGallery({required this.product, required this.isOwner});
  final AgriculturalProduct product;
  final bool isOwner;

  @override
  Widget build(BuildContext context) {
    final images = product.fotografias.isNotEmpty
        ? product.fotografias
        : product.imagenUrl == null
        ? const <String>[]
        : <String>[product.imagenUrl!];
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = (constraints.maxWidth * .72)
            .clamp(250.0, 360.0)
            .toDouble();
        return ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: SizedBox(
            width: double.infinity,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: AppColors.primarySurface,
                  child: images.isEmpty
                      ? const Center(
                          child: Icon(
                            Icons.eco_outlined,
                            size: 72,
                            color: AppColors.primary,
                          ),
                        )
                      : PageView.builder(
                          itemCount: images.length,
                          itemBuilder: (context, index) => CachedNetworkImage(
                            imageUrl: images[index],
                            fit: BoxFit.contain,
                            placeholder: (_, _) => const SkeletonBlock(),
                            errorWidget: (_, _, _) => const Center(
                              child: Icon(
                                Icons.broken_image_outlined,
                                size: 48,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                ),
                if (!isOwner)
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Material(
                      color: AppColors.surface.withValues(alpha: .96),
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: FavoriteToggleButton(product: product),
                    ),
                  ),
                if (images.length > 1)
                  Positioned(
                    bottom: 12,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.textPrimary.withValues(alpha: .62),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          child: Text(
                            '${images.length} fotos · desliza para ver',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: AppColors.surface),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ).animate().fadeIn(duration: 280.ms).slideY(begin: .025, end: 0);
      },
    );
  }
}

/// Presenta el nombre, categoria y fase del producto.
class _ProductHeading extends StatelessWidget {
  const _ProductHeading({required this.product});
  final AgriculturalProduct product;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.primarySurface,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          product.phaseName,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: AppColors.primaryDark,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const SizedBox(height: 10),
      Text(
        product.name,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 28,
          fontWeight: FontWeight.w800,
          color: AppColors.textPrimary,
        ),
      ),
      // La sección solo aparece cuando existe texto informado por el productor.
      if (product.description?.trim().isNotEmpty == true) ...[
        const SizedBox(height: 12),
        Text('Descripción', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(product.description!),
      ],
      const SizedBox(height: 4),
      Row(
        children: [
          const Icon(
            Icons.category_outlined,
            size: 18,
            color: AppColors.primary,
          ),
          const SizedBox(width: 6),
          Text(
            product.categoryName,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    ],
  );
}

/// Agrupa cantidad, precio y fecha estimada del producto.
class _ProductFacts extends StatelessWidget {
  const _ProductFacts({required this.product});
  final AgriculturalProduct product;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: _FactCard(
              icon: Icons.inventory_2_outlined,
              label: product.quantityLabel,
              value: product.quantityWithUnit,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _FactCard(
              icon: Icons.payments_outlined,
              label: 'Precio unitario',
              value: product.priceWithUnit,
              emphasize: true,
            ),
          ),
        ],
      ),
      if (product.estimatedHarvestDate != null) ...[
        const SizedBox(height: 12),
        _FactCard(
          icon: Icons.calendar_month_outlined,
          label: 'Cosecha estimada',
          value: _date(product.estimatedHarvestDate!),
          horizontal: true,
        ),
      ],
    ],
  );

  String _date(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
}

/// Presenta un dato del producto en una tarjeta.
class _FactCard extends StatelessWidget {
  const _FactCard({
    required this.icon,
    required this.label,
    required this.value,
    this.emphasize = false,
    this.horizontal = false,
  });
  final IconData icon;
  final String label;
  final String value;
  final bool emphasize;
  final bool horizontal;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.divider.withValues(alpha: .7)),
    ),
    child: horizontal
        ? Row(
            children: [
              Icon(icon, color: AppColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: _FactText(label: label, value: value),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: AppColors.primary),
              const SizedBox(height: 10),
              _FactText(label: label, value: value, emphasize: emphasize),
            ],
          ),
  );
}

/// Presenta la etiqueta y el valor de un dato.
class _FactText extends StatelessWidget {
  const _FactText({
    required this.label,
    required this.value,
    this.emphasize = false,
  });
  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: AppColors.textSecondary),
      ),
      const SizedBox(height: 3),
      Text(
        value,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: emphasize ? AppColors.primaryDark : AppColors.textPrimary,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

/// Presenta la informacion publica disponible del productor.
class _ProducerCard extends StatelessWidget {
  const _ProducerCard({
    required this.location,
    required this.avatarUrl,
    required this.loading,
    required this.onTap,
  });
  final PublicProducerLocation? location;
  final String? avatarUrl;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final alias = location?.alias ?? 'Productor de Agro+';
    final initial = alias.trim().isEmpty ? 'P' : alias.trim()[0].toUpperCase();
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.divider.withValues(alpha: .7)),
          ),
          child: Row(
            children: [
              PublicProfileAvatar(
                radius: 27,
                initial: initial,
                imageUrl: avatarUrl,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Vendido por',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      loading ? 'Cargando productor…' : alias,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    if (location != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              '${location!.placeName} · zona aproximada',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: AppColors.textSecondary),
                            ),
                          ),
                        ],
                      ),
                    ] else if (!loading)
                      Text(
                        'Productor local',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AppColors.textSecondary),
                      ),
                  ],
                ),
              ),
              if (onTap != null)
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.primary,
                ),
            ],
          ),
        ),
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
    required this.onQuantity,
    required this.onInventory,
    required this.inventory,
  });
  final AgriculturalProduct product;
  final bool isSubmitting;
  final VoidCallback onEdit;
  final VoidCallback? onQuantity;
  final VoidCallback? onInventory;
  final Future<ProductInventory>? inventory;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const Icon(Icons.visibility_outlined, color: AppColors.primary),
          const SizedBox(width: 8),
          // El estado ocupa el ancho disponible y se ajusta con texto ampliado.
          Expanded(child: Text('Estado: ${product.visibilityLabel}')),
        ],
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: isSubmitting ? null : onEdit,
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Editar publicación'),
      ),
      const SizedBox(height: 8),
      if (onInventory != null) ...[
        OutlinedButton.icon(
          onPressed: isSubmitting ? null : onInventory,
          icon: const Icon(Icons.inventory_2_outlined),
          label: const Text('Inventario'),
        ),
        FutureBuilder<ProductInventory>(
          future: inventory,
          builder: (context, snapshot) => snapshot.data?.incorporated == false
              ? TextButton(
                  onPressed: isSubmitting ? null : onQuantity,
                  child: const Text('Actualizar cantidad'),
                )
              : const SizedBox.shrink(),
        ),
      ] else
        OutlinedButton.icon(
          onPressed: isSubmitting ? null : onQuantity,
          icon: const Icon(Icons.inventory_2_outlined),
          label: const Text('Actualizar cantidad'),
        ),
      const SizedBox(height: 8),
      ProductDeleteButton(
        product: product,
        onDeleted: () => context.go(AppRoutes.products),
      ),
      const SizedBox(height: 8),
      // La eliminacion definitiva exige confirmacion y validacion del servidor.
      FutureBuilder<ProductInventory>(
        future: inventory,
        builder: (context, snapshot) {
          if (snapshot.data?.incorporated == true) {
            return const _Notice(
              text: 'El historial de inventario protege esta publicación del borrado definitivo.',
            );
          }
          if (inventory != null && snapshot.data == null) {
            return const SizedBox.shrink();
          }
          return ProductPermanentDeleteButton(
            product: product,
            busy: isSubmitting,
            onConfirmed: (name) => context
                .read<ProductsViewModel>()
                .permanentlyDeleteProduct(product.id, name),
            errorMessage: () => context.read<ProductsViewModel>().errorMessage,
            onDeleted: () => context.go(AppRoutes.products),
          );
        },
      ),
      const SizedBox(height: 8),
      const _Notice(
        text: 'Las consultas de compradores aparecerán en Conversaciones > Solicitudes.',
      ),
    ],
  );
}

/// Presenta la consulta al productor para publicaciones disponibles.
class _ContactFooter extends StatelessWidget {
  const _ContactFooter({required this.product});
  final AgriculturalProduct product;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border(
        top: BorderSide(color: AppColors.divider.withValues(alpha: .75)),
      ),
      boxShadow: [
        BoxShadow(
          color: AppColors.textPrimary.withValues(alpha: .05),
          blurRadius: 14,
          offset: const Offset(0, -4),
        ),
      ],
    ),
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Consulta disponibilidad y coordina directamente con el productor.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 8),
          ContactProducerButton(product: product),
        ],
      ),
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
