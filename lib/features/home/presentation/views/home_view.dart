import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/agro_icons.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/network/marketplace_revision.dart';
import '../../../../core/router/navigation.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../../core/widgets/skeleton_block.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../main/presentation/views/main_navigation_view.dart';
import '../../../products/data/models/agricultural_product.dart';
import '../../../products/presentation/viewmodels/products_viewmodel.dart';
import '../../../products/presentation/widgets/product_card.dart';
import '../../../products/presentation/widgets/product_search_field.dart';
import '../../../weather/presentation/widgets/weather_summary_card.dart';
import '../widgets/home_role_shortcuts.dart';

/// Inicio breve; el encabezado institucional pertenece al shell compartido.
class HomeView extends StatefulWidget {
  const HomeView({super.key});

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  ModuleRefreshRegistry? _refreshRegistry;
  final _searchController = TextEditingController();
  Timer? _freshnessTimer;
  bool _wasActive = false;

  @override
  void initState() {
    super.initState();
    MarketplaceRevision.changes.addListener(_refreshProductSnapshot);
    _freshnessTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted &&
          TickerMode.valuesOf(context).enabled &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        context.read<ProductsViewModel>().loadCatalogue();
      }
    });
  }

  void _refreshProductSnapshot() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && TickerMode.valuesOf(context).enabled) {
        unawaited(context.read<ProductsViewModel>().loadCatalogue());
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (active && !_wasActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<ProductsViewModel>().loadCatalogue();
      });
    }
    _wasActive = active;
    final registry = ModuleRefreshScope.maybeOf(context);
    if (identical(registry, _refreshRegistry)) return;
    _refreshRegistry?.unregister(AppRoutes.home);
    _refreshRegistry = registry;
    _refreshRegistry?.register(AppRoutes.home, _refresh);
  }

  @override
  void dispose() {
    MarketplaceRevision.changes.removeListener(_refreshProductSnapshot);
    _refreshRegistry?.unregister(AppRoutes.home);
    _freshnessTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refresh() =>
      context.read<ProductsViewModel>().loadCatalogue(force: true);

  void _openCatalog({String? query}) {
    final term = query?.trim() ?? '';
    context.go(
      Uri(
        path: AppRoutes.products,
        queryParameters: term.isEmpty ? null : {'q': term},
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context
        .select<
          AuthViewModel,
          ({bool producer, bool readOnly, String? id, String name})
        >(
          (a) => (
            producer: a.showsProducerNavigation,
            readOnly: a.isAdminProducerMode || a.selectedRole == UserRole.admin,
            id: a.currentUser?.id,
            name: a.displayName,
          ),
        );
    final products = context.watch<ProductsViewModel>();
    final recentProducts = products.products
        .where(
          (product) =>
              product.isPublished &&
              !product.isOrganic &&
              (!auth.producer || product.producerId != auth.id),
        )
        .take(2)
        .toList();
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: SizedBox(
          width: 760,
          child: SafeArea(
            top: false,
            child: RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _refresh,
              child: ListView(
                key: const PageStorageKey('home-scroll'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AgroUi.inset,
                  16,
                  AgroUi.inset,
                  24,
                ),
                children: [
                  Text(
                    'Hola, ${auth.name}',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    auth.producer
                        ? 'Tu actividad agrícola, en un solo lugar.'
                        : 'Descubre productos y conoce a sus productores.',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  ProductSearchField(
                    controller: _searchController,
                    account: auth.readOnly ? null : auth.id,
                    hint: 'Buscar productos o categorías',
                    onSubmitted: (value) => _openCatalog(query: value),
                  ),
                  const SizedBox(height: 16),
                  _buildServices(
                    context,
                    producer: auth.producer,
                    canManage: !auth.readOnly,
                  ),
                  if (auth.readOnly)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Modo productor · Consulta. Las acciones comerciales se habilitarán en una próxima etapa.',
                      ),
                    ),
                  if (!auth.readOnly) ...[
                    const SizedBox(height: 16),
                    HomeRoleShortcuts(producer: auth.producer, canManage: true),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Productos para descubrir',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      TextButton(
                        onPressed: () => _openCatalog(),
                        child: const Text('Ver catálogo'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _buildProducts(products, recentProducts),
                  const SizedBox(height: AgroUi.spaceSm),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    onTap: () => context.go(AppRoutes.map),
                    leading: const Icon(
                      AgroIcons.map,
                      color: AppColors.primaryDark,
                    ),
                    title: Text(
                      'Productores de tu zona',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    subtitle: Text(
                      'Explora productos y recorridos públicos en el mapa.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                  ),
                  Center(
                    child: TextButton(
                      onPressed: () =>
                          context.pushOnce(AppRoutes.profileSupport),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.textSecondary,
                        minimumSize: const Size(48, 48),
                        textStyle: Theme.of(context).textTheme.labelSmall,
                      ),
                      child: const Text('¿Necesitas ayuda?'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildServices(
    BuildContext context, {
    required bool producer,
    required bool canManage,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (producer) const WeatherSummaryCard(compact: true),
        if (producer && canManage) const SizedBox(height: AgroUi.spaceSm),
        if (canManage)
          AgroPanel(
            padding: const EdgeInsets.all(AgroUi.gap),
            color: AppColors.primarySurface,
            onTap: () => context.pushOnce(AppRoutes.assistant),
            child: Row(
              children: [
                const Icon(AgroIcons.assistant, color: AppColors.primaryDark),
                const SizedBox(width: AgroUi.gap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Asistente AGRO+',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Consulta productos, pedidos y visitas.',
                        maxLines:
                            MediaQuery.textScalerOf(context).scale(1) > 1.3
                            ? null
                            : 2,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right_rounded, size: 20),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildProducts(
    ProductsViewModel model,
    List<AgriculturalProduct> products,
  ) {
    if (products.isEmpty &&
        (model.catalogueStatus == ProductsStatus.idle ||
            model.catalogueStatus == ProductsStatus.loading)) {
      return Semantics(
        label: 'Preparando publicaciones',
        child: const SkeletonBlock(height: 112),
      );
    }
    if (products.isEmpty) {
      final failed = model.catalogueStatus == ProductsStatus.error;
      return AgroPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              failed
                  ? 'No pudimos cargar las publicaciones.'
                  : 'Aún no hay publicaciones para descubrir.',
            ),
            TextButton(
              onPressed: failed
                  ? () => model.loadCatalogue(force: true)
                  : () => _openCatalog(),
              child: Text(failed ? 'Reintentar' : 'Ver catálogo'),
            ),
          ],
        ),
      );
    }
    return AgroPanel(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var index = 0; index < products.length; index++) ...[
            if (index > 0) const Divider(height: 1, indent: 12, endIndent: 12),
            _HomeProductRow(product: products[index]),
          ],
        ],
      ),
    );
  }
}

/// Reutiliza la portada y los textos comerciales del catálogo, sin su cuadrícula.
class _HomeProductRow extends StatelessWidget {
  const _HomeProductRow({required this.product});
  final AgriculturalProduct product;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => context.pushOnce(
      '${AppRoutes.products}/${Uri.encodeComponent(product.id)}',
    ),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 64,
                height: 72,
                child: imagenProducto(product.imagenUrl, height: 72),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  '${product.phaseName} · ${product.categoryName}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  product.priceWithUnit,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: AppColors.primaryDark,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (product.isPresale || product.isAlternativeChannels)
                  Text(
                    product.phaseNotice,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right_rounded, size: 20),
        ],
      ),
    ),
  );
}
