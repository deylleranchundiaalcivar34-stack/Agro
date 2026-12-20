import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/analytics/usage_analytics_consent.dart';
import '../../../../core/constants/app_durations.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../profile/presentation/widgets/permission_onboarding_tip.dart';
import '../../../profile/presentation/widgets/profile_avatar_action.dart';
import '../../../profile/presentation/widgets/profile_notifications_action.dart';
import '../../../profile/presentation/widgets/public_profile_avatar.dart';

typedef ModuleRefreshCallback = Future<void> Function();

/// Registra las acciones de actualizacion de cada modulo.
class ModuleRefreshRegistry {
  final Map<String, ModuleRefreshCallback> _callbacks = {};

  void register(String module, ModuleRefreshCallback callback) {
    _callbacks[module] = callback;
  }

  void unregister(String module) => _callbacks.remove(module);

  Future<void> refresh(String module) async {
    await _callbacks[module]?.call();
  }
}

/// Comparte el registro de actualizacion con las vistas hijas.
class ModuleRefreshScope extends InheritedWidget {
  const ModuleRefreshScope({
    super.key,
    required this.registry,
    required super.child,
  });

  final ModuleRefreshRegistry registry;

  static ModuleRefreshRegistry? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ModuleRefreshScope>()?.registry;

  @override
  bool updateShouldNotify(ModuleRefreshScope oldWidget) =>
      !identical(registry, oldWidget.registry);
}

/// Agrupa los datos de la cabecera de una conversacion.
class ChatRoomHeaderData {
  const ChatRoomHeaderData({
    required this.name,
    required this.initial,
    required this.subtitle,
    this.avatarUrl,
    this.onOpenContact,
  });

  final String name;
  final String initial;
  final String subtitle;
  final String? avatarUrl;
  final VoidCallback? onOpenContact;
}

/// Publica los cambios de la cabecera de conversacion.
class ChatRoomHeaderController extends ValueNotifier<ChatRoomHeaderData?> {
  ChatRoomHeaderController() : super(null);

  void show(ChatRoomHeaderData data) {
    value = data;
  }

  void clear() {
    if (value == null) return;
    value = null;
  }
}

/// Comparte el controlador de cabecera con la conversacion.
class ChatRoomHeaderScope extends InheritedWidget {
  const ChatRoomHeaderScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final ChatRoomHeaderController controller;

  static ChatRoomHeaderController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ChatRoomHeaderScope>()?.controller;

  @override
  bool updateShouldNotify(ChatRoomHeaderScope oldWidget) =>
      !identical(controller, oldWidget.controller);
}

/// Presenta la navegacion principal y sus destinos.
class MainNavigationView extends StatefulWidget {
  final StatefulNavigationShell navigationShell;
  final String locationPath;

  const MainNavigationView({
    super.key,
    required this.navigationShell,
    required this.locationPath,
  });

  @override
  State<MainNavigationView> createState() => _MainNavigationViewState();
}

/// Keeps each module's navigator and scroll state without sliding other modules.
class ModuleBranchContainer extends StatelessWidget {
  const ModuleBranchContainer({
    super.key,
    required this.navigationShell,
    required this.children,
  });

  final StatefulNavigationShell navigationShell;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final keyboardInset =
        context
            .dependOnInheritedWidgetOfExactType<_ModuleKeyboardInset>()
            ?.bottom ??
        0.0;
    final activeIndex = navigationShell.currentIndex;
    return LayoutBuilder(
      builder: (context, constraints) => IndexedStack(
        key: const Key('module-stack'),
        index: activeIndex,
        sizing: StackFit.expand,
        children: [
          for (var index = 0; index < children.length; index++)
            TickerMode(
              key: Key('branch-ticker-mode-$index'),
              enabled: index == activeIndex,
              child: ExcludeFocus(
                excluding: index != activeIndex,
                // Hidden modules retain their layout while the visible one resizes.
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: index == activeIndex
                      ? null
                      : constraints.maxHeight + keyboardInset,
                  maxHeight: index == activeIndex
                      ? null
                      : constraints.maxHeight + keyboardInset,
                  child: children[index],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// The shell consumes the IME inset before passing MediaQuery to its body.
class _ModuleKeyboardInset extends InheritedWidget {
  const _ModuleKeyboardInset({required this.bottom, required super.child});

  final double bottom;

  @override
  bool updateShouldNotify(_ModuleKeyboardInset oldWidget) =>
      bottom != oldWidget.bottom;
}

/// Gestiona los destinos y las cabeceras de navegacion.
class _MainNavigationViewState extends State<MainNavigationView> {
  final _refreshRegistry = ModuleRefreshRegistry();
  final _chatHeaderController = ChatRoomHeaderController();

  static const List<NavigationDestination> _buyerDestinations = [
    NavigationDestination(
      label: 'Inicio',
      icon: Icon(Icons.home_outlined),
      selectedIcon: Icon(Icons.home_rounded),
    ),
    NavigationDestination(
      label: 'Comprar',
      icon: Icon(Icons.grid_view_outlined),
      selectedIcon: Icon(Icons.grid_view_rounded),
    ),
    NavigationDestination(
      label: 'Mapa',
      icon: Icon(Icons.map_outlined),
      selectedIcon: Icon(Icons.map_rounded),
    ),
    NavigationDestination(
      label: 'Chat',
      icon: Icon(Icons.chat_bubble_outline_rounded),
      selectedIcon: Icon(Icons.chat_bubble_rounded),
    ),
  ];

  bool _isMainDestination(String location) => const {
    AppRoutes.home,
    AppRoutes.products,
    AppRoutes.map,
    AppRoutes.chatList,
  }.contains(location);

  bool _isChatRoomRoute(String location) =>
      location.startsWith('${AppRoutes.chatList}/') &&
      location != AppRoutes.contactRequests;

  String _moduleTitle(String location) => switch (location) {
    AppRoutes.home => 'Agro+',
    AppRoutes.products => 'Catálogo',
    AppRoutes.map => 'Mapa de productores',
    AppRoutes.chatList => 'Mensajes Agro+',
    _ => 'Agro+',
  };

  @override
  void didUpdateWidget(covariant MainNavigationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.locationPath != widget.locationPath) {
      _chatHeaderController.clear();
    }
  }

  @override
  void dispose() {
    _chatHeaderController.dispose();
    super.dispose();
  }

  /// Cambia la rama mediante el destino seleccionado.
  void _onTabSelected(int index) {
    if (index == widget.navigationShell.currentIndex) return;
    FocusManager.instance.primaryFocus?.unfocus();
    widget.navigationShell.goBranch(index, initialLocation: false);
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.locationPath;
    final isMainDestination = _isMainDestination(location);
    final isContactRequests = location == AppRoutes.contactRequests;
    final isChatRoom = _isChatRoomRoute(location);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: isMainDestination
          ? AgroPageAppBar(
              appBarKey: const Key('persistent-module-app-bar'),
              logoKey: const Key('agro-app-logo'),
              title: _moduleTitle(location),
              showBackButton: false,
              actions: const [
                ProfileNotificationsAction(),
                ProfileAvatarAction(),
              ],
            )
          : isContactRequests
          ? AgroPageAppBar(
              appBarKey: const Key('persistent-module-app-bar'),
              logoKey: const Key('agro-app-logo'),
              title: 'Solicitudes de contacto',
              onBack: () => context.go(AppRoutes.chatList),
            )
          : isChatRoom
          ? _buildChatRoomAppBar(context)
          : null,
      body: ChatRoomHeaderScope(
        controller: _chatHeaderController,
        child: ModuleRefreshScope(
          registry: _refreshRegistry,
          child: _ModuleKeyboardInset(
            bottom: keyboardInset,
            child: widget.navigationShell,
          ),
        ),
      ),
      bottomNavigationBar: isMainDestination && keyboardInset == 0
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (location == AppRoutes.home) ...[
                  const UsageAnalyticsConsentBanner(),
                  const PermissionOnboardingTip(),
                ],
                _buildNavigationBar(context),
              ],
            )
          : null,
    );
  }

  PreferredSizeWidget _buildChatRoomAppBar(BuildContext context) =>
      AgroPageAppBar(
        appBarKey: const Key('persistent-module-app-bar'),
        logoKey: const Key('agro-app-logo'),
        title: 'Conversacion',
        backTooltip: 'Volver a conversaciones',
        onBack: () => context.pop(),
        titleContent: ValueListenableBuilder<ChatRoomHeaderData?>(
          valueListenable: _chatHeaderController,
          builder: (context, data, _) => InkWell(
            onTap: data?.onOpenContact,
            borderRadius: BorderRadius.circular(24),
            child: Row(
              children: [
                PublicProfileAvatar(
                  radius: 18,
                  initial: data?.initial ?? 'A',
                  imageUrl: data?.avatarUrl,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data?.name ?? 'Conversacion',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: AppColors.surface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        data?.subtitle ?? 'Mensajes Agro+',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.surface.withValues(alpha: .82),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          ValueListenableBuilder<ChatRoomHeaderData?>(
            valueListenable: _chatHeaderController,
            builder: (context, data, _) => IconButton(
              tooltip: 'Informacion del contacto',
              onPressed: data?.onOpenContact,
              icon: const Icon(Icons.info_outline_rounded),
            ),
          ),
        ],
      );

  Widget _buildNavigationBar(BuildContext context) {
    final auth = context.watch<AuthViewModel>();
    final isProducer = auth.showsProducerNavigation;
    final isMarketplaceUser = auth.selectedRole == UserRole.buyer || isProducer;
    final Widget bar = isProducer
        ? _buildProducerNavigation(
            context,
            canPublish: !auth.isAdminProducerMode,
          )
        : NavigationBar(
            animationDuration: Duration.zero,
            selectedIndex: widget.navigationShell.currentIndex,
            onDestinationSelected: _onTabSelected,
            destinations: isMarketplaceUser
                ? _buyerDestinations
                : [
                    _buyerDestinations[0],
                    const NavigationDestination(
                      label: 'Catalogo',
                      icon: Icon(Icons.grid_view_outlined),
                      selectedIcon: Icon(Icons.grid_view_rounded),
                    ),
                    ..._buyerDestinations.skip(2),
                  ],
            backgroundColor: AppColors.surface,
            indicatorColor: AppColors.primarySurface,
            elevation: 0,
            height: 72,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          );
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(color: AppColors.divider.withValues(alpha: .55)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SizedBox(width: double.infinity, child: bar),
          ),
        ),
      ),
    );
  }

  // Conserva el acceso rápido del productor y muestra el límite de la etapa.
  Widget _buildProducerNavigation(
    BuildContext context, {
    required bool canPublish,
  }) {
    return SizedBox(
      height: _producerNavigationHeight(context),
      child: Row(
        children: [
          _producerDestination(
            context,
            branchIndex: 0,
            label: 'Inicio',
            icon: Icons.home_outlined,
            selectedIcon: Icons.home_rounded,
          ),
          _producerDestination(
            context,
            branchIndex: 1,
            label: 'Comprar',
            icon: Icons.grid_view_outlined,
            selectedIcon: Icons.grid_view_rounded,
          ),
          Expanded(
            child: Center(
              child: Semantics(
                button: true,
                label: 'Publicar producto',
                child: IconButton(
                  onPressed: canPublish
                      ? () => context.go(AppRoutes.productCreate)
                      : null,
                  tooltip: canPublish
                      ? 'Publicar producto'
                      : 'Publicación no disponible',
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.surface,
                    shape: const CircleBorder(),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 24),
                ),
              ),
            ),
          ),
          _producerDestination(
            context,
            branchIndex: 2,
            label: 'Mapa',
            icon: Icons.map_outlined,
            selectedIcon: Icons.map_rounded,
          ),
          _producerDestination(
            context,
            branchIndex: 3,
            label: 'Chat',
            icon: Icons.chat_bubble_outline_rounded,
            selectedIcon: Icons.chat_bubble_rounded,
          ),
        ],
      ),
    );
  }

  Widget _producerDestination(
    BuildContext context, {
    required int branchIndex,
    required String label,
    required IconData icon,
    required IconData selectedIcon,
  }) {
    final selected = widget.navigationShell.currentIndex == branchIndex;
    final theme = Theme.of(context);
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Tooltip(
          message: label,
          child: InkWell(
            onTap: () => _onTabSelected(branchIndex),
            child: SizedBox(
              height: _producerNavigationHeight(context),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedContainer(
                    duration: AppDurations.resolve(
                      context,
                      AppDurations.stateChange,
                    ),
                    width: 48,
                    height: 32,
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.primarySurface
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(
                      selected ? selectedIcon : icon,
                      color: selected
                          ? AppColors.primaryDark
                          : AppColors.textSecondary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: selected
                          ? AppColors.primaryDark
                          : AppColors.textSecondary,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      fontSize: 12,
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

  double _producerNavigationHeight(BuildContext context) {
    final lineHeight = Theme.of(context).textTheme.labelSmall?.height ?? 1.45;
    return (40 + MediaQuery.textScalerOf(context).scale(12) * lineHeight).clamp(
      64.0,
      double.infinity,
    );
  }
}
