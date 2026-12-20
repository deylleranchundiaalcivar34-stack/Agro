import '../../../assistant/presentation/assistant_view.dart';
import '../../../../core/router/navigation.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/network/marketplace_revision.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../main/presentation/views/main_navigation_view.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../products/data/models/agricultural_product.dart';
import '../../../products/presentation/viewmodels/products_viewmodel.dart';
import '../../../products/presentation/widgets/product_card.dart';
import '../../../weather/presentation/widgets/weather_summary_card.dart';
import '../viewmodels/home_viewmodel.dart';

/// Presenta el inicio de la aplicacion.
class HomeView extends StatelessWidget {
  const HomeView({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.read<HomeViewModel?>() != null) return const _HomeViewContent();
    return ChangeNotifierProvider(
      create: (_) => HomeViewModel(supabaseService: SupabaseService()),
      child: const _HomeViewContent(),
    );
  }
}

/// Agrupa el contenido principal de la pantalla de inicio.
class _HomeViewContent extends StatefulWidget {
  const _HomeViewContent();

  @override
  State<_HomeViewContent> createState() => _HomeViewContentState();
}

/// Gestiona el estado y las interacciones del inicio.
class _HomeViewContentState extends State<_HomeViewContent> {
  ModuleRefreshRegistry? _refreshRegistry;
  final _searchController = TextEditingController();
  Timer? _freshnessTimer;

  @override
  void initState() {
    super.initState();
    MarketplaceRevision.changes.addListener(_refreshProductSnapshot);
    _freshnessTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted &&
          TickerMode.valuesOf(context).enabled &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        context.read<HomeViewModel>().refresh(force: false);
        context.read<ProductsViewModel>().loadCatalogue();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final products = context.read<ProductsViewModel>();
      products.loadCatalogue();
    });
  }

  // Actualiza el saldo mostrado después de operaciones locales de stock.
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
    if (TickerMode.valuesOf(context).enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<HomeViewModel>().refresh(force: false);
          context.read<ProductsViewModel>().loadCatalogue();
        }
      });
    }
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

  Future<void> _refresh() async {
    await Future.wait<void>([
      context.read<HomeViewModel>().refresh(),
      context.read<ProductsViewModel>().loadCatalogue(force: true),
    ]);
  }

  void _openCatalog({String? query, String? category}) {
    final trimmedQuery = query?.trim() ?? '';
    final uri = Uri(
      path: AppRoutes.products,
      queryParameters: {
        if (trimmedQuery.isNotEmpty) 'q': trimmedQuery,
        if (category != null && category.isNotEmpty) 'category': category,
      },
    );
    context.go(uri.toString());
  }

  @override
  Widget build(BuildContext context) {
    final home = context.watch<HomeViewModel>();
    final auth = context
        .select<
          AuthViewModel,
          ({
            bool isProducer,
            bool isAdminProducerMode,
            String? id,
            String name,
            UserRole role,
          })
        >(
          (a) => (
            isProducer: a.showsProducerNavigation,
            isAdminProducerMode: a.isAdminProducerMode,
            id: a.currentUser?.id,
            name: a.displayName,
            role: a.selectedRole,
          ),
        );
    final products = context.read<ProductsViewModel>();
    final catalogue = context
        .select<
          ProductsViewModel,
          (ProductsStatus, List<AgriculturalProduct>, Object, bool, String?)
        >(
          (p) => (
            p.catalogueStatus,
            p.products,
            p.categories,
            p.categoriesLoading,
            p.categoryError,
          ),
        );
    final isProducer = auth.isProducer;
    final userId = auth.id;
    final discoverProducts = catalogue.$2
        .where(
          (product) =>
              product.isPublished &&
              !product.isOrganic &&
              (!isProducer || product.producerId != userId),
        )
        .toList();
    final recentProducts = discoverProducts.take(8).toList();
    // Mostrar el catálogo completo aunque todavía no haya publicaciones en
    // una categoría (por ejemplo, cuando un productor recién va a ofrecerla).
    final availableCategories = products.categories;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          color: AppColors.primary,
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AgroUi.inset,
              16,
              AgroUi.inset,
              24,
            ),
            children: [
              _buildHeader(context, auth.name, isProducer: isProducer),
              const SizedBox(height: 20),
              _buildMarketplaceHero(context, isProducer: isProducer),
              if (!auth.isAdminProducerMode && auth.role != UserRole.admin) ...[
                const SizedBox(height: 16),
                AgroPanel(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  onTap: () => pushPageOnce(
                    context,
                    AgroPageRoute(builder: (_) => const AssistantView()),
                  ),
                  child: const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.auto_awesome_outlined,
                      color: AppColors.primary,
                    ),
                    title: Text('Asistente AGRO+'),
                    subtitle: Text('Consultas agrícolas por texto'),
                    trailing: Icon(Icons.chevron_right),
                  ),
                ),
              ],
              // El administrador puede consultar el mercado mientras se validan las escrituras.
              if (auth.isAdminProducerMode)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Modo productor · Consulta. Las acciones comerciales se habilitarán en una próxima etapa.',
                  ),
                ),
              if (isProducer) ...[
                const SizedBox(height: 16),
                const WeatherSummaryCard(),
              ],
              const SizedBox(height: 20),
              _buildSearchField(),
              ...[
                const SizedBox(height: 24),
                _buildSectionHeading(
                  context,
                  title: 'Explora por categoria',
                  action: TextButton(
                    onPressed: () => _openCatalog(),
                    child: const Text('Ver todas'),
                  ),
                ),
                const SizedBox(height: 10),
                if (catalogue.$4 && availableCategories.isEmpty)
                  const SizedBox(
                    height: 44,
                    child: Center(child: Text('Preparando categorías…')),
                  )
                else if (catalogue.$5 != null && availableCategories.isEmpty)
                  _buildInlineProblem(
                    context,
                    message: 'No pudimos cargar las categorias.',
                    action: TextButton(
                      onPressed: () => products.loadCategories(force: true),
                      child: const Text('Reintentar'),
                    ),
                  )
                else if (availableCategories.isEmpty)
                  Text(
                    'Todavia no hay categorias disponibles.',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: AppColors.textSecondary),
                  )
                else
                  SizedBox(
                    height: 44,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: availableCategories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final category = availableCategories[index];
                        return ActionChip(
                          avatar: const Icon(
                            Icons.eco_outlined,
                            size: 18,
                            color: AppColors.primaryDark,
                          ),
                          label: Text(category.name),
                          onPressed: () =>
                              _openCatalog(category: category.name),
                          backgroundColor: AppColors.primarySurface,
                          labelStyle: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(color: AppColors.primaryDark),
                          side: BorderSide.none,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        );
                      },
                    ),
                  ),
              ],
              ...[
                const SizedBox(height: 24),
                _buildSectionHeading(
                  context,
                  title: 'Cosechas para descubrir',
                  action: TextButton(
                    onPressed: () => _openCatalog(),
                    child: const Text('Ver catalogo'),
                  ),
                ),
                const SizedBox(height: 10),
                _buildProductShelf(context, products, recentProducts),
              ],
              const SizedBox(height: 24),
              _buildMapCard(context),
              if (!isProducer) ...[
                const SizedBox(height: 24),
                _buildSummary(context, home),
              ],
              const SizedBox(height: 12),
              _buildChatShortcut(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    String name, {
    required bool isProducer,
  }) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hola, $name',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                isProducer
                    ? 'Gestiona tus cosechas y explora otros productores'
                    : 'Productos frescos, directo del campo',
                maxLines: 2,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMarketplaceHero(
    BuildContext context, {
    required bool isProducer,
  }) {
    final theme = Theme.of(context);
    return AgroPanel(
      color: AppColors.primarySurface,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isProducer
                      ? 'Tu cosecha tambien encuentra mercado'
                      : 'Del campo a tu mano',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: AppColors.primaryDark,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isProducer
                      ? 'Administra tus lotes y descubre productos de otras personas.'
                      : 'Encuentra cosechas y conecta directamente con productores.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _openCatalog(),
                  icon: const Icon(Icons.storefront_outlined),
                  label: const Text('Explorar productos'),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.agriculture_rounded,
            size: 32,
            color: AppColors.primaryDark,
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      textInputAction: TextInputAction.search,
      onSubmitted: (value) => _openCatalog(query: value),
      decoration: AgroUi.search(
        'Buscar productos o categorías',
        action: IconButton(
          tooltip: 'Buscar en el catálogo',
          onPressed: () => _openCatalog(query: _searchController.text),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
    );
  }

  Widget _buildSectionHeading(
    BuildContext context, {
    required String title,
    Widget? action,
  }) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      ?action,
    ],
  );

  Widget _buildProductShelf(
    BuildContext context,
    ProductsViewModel viewModel,
    List<AgriculturalProduct> recentProducts,
  ) {
    if ((viewModel.catalogueStatus == ProductsStatus.idle ||
            viewModel.catalogueStatus == ProductsStatus.loading) &&
        recentProducts.isEmpty) {
      return SizedBox(
        height: 136 + MediaQuery.textScalerOf(context).scale(240),
        child: const AgroPanel(
          child: Center(child: Text('Preparando publicaciones…')),
        ),
      );
    }
    if (viewModel.catalogueStatus == ProductsStatus.error &&
        recentProducts.isEmpty) {
      return _ProductStateCard(
        icon: Icons.cloud_off_outlined,
        message: viewModel.errorMessage ?? 'No se pudo cargar el catalogo.',
        actionLabel: 'Reintentar',
        onPressed: () => viewModel.loadCatalogue(force: true),
      );
    }
    if (recentProducts.isEmpty) {
      return _ProductStateCard(
        icon: Icons.eco_outlined,
        message:
            'Aun no hay publicaciones disponibles. Puedes revisar el catalogo.',
        actionLabel: 'Abrir catalogo',
        onPressed: () => _openCatalog(),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth < 360
            ? constraints.maxWidth * 0.78
            : 228.0;
        const imageHeight = 136.0;
        final products = recentProducts;
        final height = products.fold<double>(0, (maxHeight, product) {
          final cardHeight = ProductCard.heightFor(
            context,
            product,
            width: width,
            imageHeight: imageHeight,
          );
          return cardHeight > maxHeight ? cardHeight : maxHeight;
        });
        return SizedBox(
          height: height > 136 + MediaQuery.textScalerOf(context).scale(240)
              ? height
              : 136 + MediaQuery.textScalerOf(context).scale(240),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: products.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final product = products[index];
              return SizedBox(
                width: width,
                child: ProductCard(
                  product: product,
                  imageHeight: imageHeight,
                  onTap: () =>
                      context.go('${AppRoutes.products}/${product.id}'),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildMapCard(BuildContext context) => AgroPanel(
    onTap: () => context.go(AppRoutes.map),
    child: Row(
      children: [
        const CircleAvatar(
          backgroundColor: AppColors.primarySurface,
          child: Icon(Icons.map_outlined, color: AppColors.primaryDark),
        ),
        const SizedBox(width: AgroUi.gap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Productores cerca de ti',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Explora zonas públicas en el mapa',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const Icon(Icons.chevron_right_rounded),
      ],
    ),
  );

  Widget _buildSummary(BuildContext context, HomeViewModel viewModel) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Actividad del catalogo',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (viewModel.errorMessage != null)
              TextButton(
                onPressed: viewModel.refresh,
                child: const Text('Reintentar'),
              )
            else
              Text(
                viewModel.summaryLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var index = 0; index < viewModel.metrics.length; index++) ...[
              if (index > 0) const SizedBox(width: 8),
              Expanded(
                child: AgroPanel(
                  padding: const EdgeInsets.all(AgroUi.gap),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 54),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          viewModel.metrics[index].value,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          viewModel.metrics[index].label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildChatShortcut(BuildContext context) => OutlinedButton.icon(
    onPressed: () => context.go(AppRoutes.chatList),
    icon: const Icon(Icons.chat_bubble_outline_rounded),
    label: const Text('Ir a mis conversaciones'),
    style: OutlinedButton.styleFrom(
      foregroundColor: AppColors.primaryDark,
      minimumSize: const Size.fromHeight(48),
      side: const BorderSide(color: AppColors.divider),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );

  Widget _buildInlineProblem(
    BuildContext context, {
    required String message,
    Widget? action,
  }) => Row(
    children: [
      Expanded(
        child: Text(
          message,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppColors.textSecondary),
        ),
      ),
      ?action,
    ],
  );
}

/// Presenta un estado de carga, error o ausencia de productos.
class _ProductStateCard extends StatelessWidget {
  const _ProductStateCard({
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AgroPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: AppColors.primary, size: 32),
        const SizedBox(height: 8),
        Text(message, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 8),
        TextButton(onPressed: onPressed, child: Text(actionLabel)),
      ],
    ),
  );
}
