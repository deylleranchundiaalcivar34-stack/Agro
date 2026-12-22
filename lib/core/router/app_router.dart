import 'auth_transition.dart';
import 'navigation.dart';
import '../../features/products/data/models/product_result_filter.dart';
import '../../features/producer_routes/presentation/views/journey_planner_view.dart';

import 'package:latlong2/latlong.dart';

import '../../features/producer_routes/presentation/views/frequent_point_create_view.dart';

import 'package:flutter/material.dart';

import '../../features/products/data/models/phase_proposal.dart';

import 'package:go_router/go_router.dart';

import '../constants/app_durations.dart';
import '../constants/app_routes.dart';
import '../widgets/agro_page_app_bar.dart';
import '../../features/auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../features/auth/presentation/views/login_view.dart';
import '../../features/auth/presentation/views/register_view.dart';
import '../../features/auth/presentation/views/forgot_password_view.dart';
import '../../features/auth/presentation/views/reset_password_view.dart';
import '../../features/auth/presentation/views/email_confirmed_view.dart';
import '../../features/auth/presentation/views/welcome_view.dart';
import '../../features/home/presentation/views/home_view.dart';
import '../../features/assistant/presentation/assistant_view.dart';
import '../../features/products/presentation/views/products_catalog_view.dart';
import '../../features/products/presentation/views/product_detail_view.dart';
import '../../features/products/presentation/views/product_create_view.dart';
import '../../features/products/presentation/views/product_edit_view.dart';
import '../../features/map/presentation/views/map_view.dart';
import '../../features/map/presentation/views/public_location_edit_view.dart';
import '../../features/producer_routes/presentation/views/frequent_points_view.dart';
import '../../features/producer_routes/presentation/views/producer_routes_view.dart';
import '../../features/producer_routes/presentation/views/visit_requests_view.dart';
import '../../features/chat/presentation/views/chat_list_view.dart';
import '../../features/chat/presentation/views/chat_room_view.dart';
import '../../features/profile/presentation/views/profile_orders_view.dart';
import '../../features/favorites/presentation/views/favorites_view.dart';
import '../../features/profile/presentation/views/profile_data_view.dart';
import '../../features/profile/presentation/views/profile_notifications_view.dart';
import '../../features/profile/presentation/views/profile_security_view.dart';
import '../../features/profile/presentation/views/profile_support_view.dart';
import '../../features/profile/presentation/views/public_producer_profile_view.dart';
import '../../features/splash/splash_view.dart';
import '../../features/main/presentation/views/main_navigation_view.dart';
import '../../features/admin/presentation/views/admin_dashboard_view.dart';
import '../../features/admin/presentation/views/admin_producer_preview_view.dart';
import '../../features/admin/presentation/views/admin_users_view.dart';
import '../../features/admin/presentation/views/admin_products_view.dart';
import '../../features/admin/presentation/views/admin_catalog_view.dart';
import '../../features/admin/presentation/views/admin_reports_view.dart';
import '../../features/admin/presentation/widgets/admin_navigation.dart';
import '../../features/producer_reports/presentation/producer_reports_view.dart';

class AppRouter {
  /// Resuelve las restricciones de navegación para el rol autenticado.
  static String? roleRedirect(
    UserRole role,
    Uri uri, {
    AdminNavigationMode mode = AdminNavigationMode.administrator,
  }) {
    final location = uri.path;
    if ((location == AppRoutes.producerReports ||
            location.startsWith('${AppRoutes.producerReports}/')) &&
        role != UserRole.producer) {
      return role == UserRole.admin && mode != AdminNavigationMode.producer
          ? AppRoutes.adminHome
          : AppRoutes.home;
    }
    final adminRoute =
        location == AppRoutes.adminHome ||
        location.startsWith('${AppRoutes.adminHome}/');
    final marketRoute = [
      AppRoutes.home,
      AppRoutes.products,
      AppRoutes.map,
      AppRoutes.chatList,
      '/producer',
      AppRoutes.publicLocation,
      AppRoutes.producerRoutes,
      AppRoutes.visitRequests,
      AppRoutes.profileOrders,
      AppRoutes.profileFavorites,
    ].any((path) => location == path || location.startsWith('$path/'));
    if (role == UserRole.admin) {
      final producerMode = mode == AdminNavigationMode.producer;
      if (location == AppRoutes.profileSelection ||
          location == AppRoutes.login ||
          location == AppRoutes.register) {
        return producerMode ? AppRoutes.home : AppRoutes.adminHome;
      }
      if (producerMode && adminRoute) return AppRoutes.home;
      if (!producerMode && marketRoute) return AppRoutes.adminHome;
      return null;
    }
    if (location == AppRoutes.profileSelection) return AppRoutes.home;
    if (adminRoute) return AppRoutes.home;
    if (role != UserRole.producer &&
        (location == AppRoutes.publicLocation ||
            location == AppRoutes.producerRoutes ||
            location.startsWith('${AppRoutes.producerRoutes}/') ||
            location == AppRoutes.productCreate ||
            (location.startsWith('${AppRoutes.products}/') &&
                location.endsWith('/edit')) ||
            (location == AppRoutes.products &&
                uri.queryParameters['mine'] == 'true'))) {
      return AppRoutes.products;
    }
    return null;
  }

  final AuthViewModel authViewModel;
  final String initialLocation;
  final _rootNavigatorKey = GlobalKey<NavigatorState>();

  AppRouter({required this.authViewModel, required this.initialLocation});

  String get _modeHome =>
      authViewModel.isVerifiedAdministrator &&
          !authViewModel.isAdminProducerMode
      ? AppRoutes.adminHome
      : AppRoutes.home;

  late final GoRouter router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: initialLocation,
    debugLogDiagnostics: false,

    redirect: (BuildContext context, GoRouterState state) {
      final isAuthenticated = authViewModel.isAuthenticated;
      final location = state.matchedLocation;

      final publicRoutes = [
        AppRoutes.welcome,
        AppRoutes.login,
        AppRoutes.register,
        AppRoutes.profileSelection,
        AppRoutes.forgotPassword,
        AppRoutes.resetPassword,
        AppRoutes.emailConfirmed,
        AppRoutes.splash,
      ];

      final isPublicRoute = publicRoutes.any(
        (route) => location.startsWith(route),
      );

      // Separa las rutas del mercado de las administrativas por rol autenticado.
      if (isAuthenticated) {
        final role = authViewModel.selectedRole;
        final verifiedRole =
            role == UserRole.admin && !authViewModel.isVerifiedAdministrator
            ? UserRole.buyer
            : role;
        final destination = roleRedirect(
          verifiedRole,
          state.uri,
          mode: authViewModel.adminMode,
        );
        if (destination != null) return destination;
      }

      if (isAuthenticated && location == AppRoutes.welcome) {
        return _modeHome;
      }

      if (!isAuthenticated && !isPublicRoute) {
        return AppRoutes.login;
      }

      if (isAuthenticated &&
          ((location == AppRoutes.login &&
                  state.uri.queryParameters['mode'] != 'admin') ||
              location == AppRoutes.register)) {
        return _modeHome;
      }

      return null;
    },

    refreshListenable: authViewModel,

    routes: [
      GoRoute(
        path: AppRoutes.adminProducerPreview,
        builder: (_, _) => const AdminProducerPreviewView(),
        routes: [
          GoRoute(
            path: 'productos/:id',
            builder: (_, state) => AdminPreviewFrame(
              child: ProductDetailView(
                productId: state.pathParameters['id']!,
                preview: true,
              ),
            ),
          ),
        ],
      ),
      // Las cuatro secciones comparten cabecera, menú y barra administrativa.
      ShellRoute(
        builder: (context, state, child) =>
            AdminNavigation(location: state.uri.path, child: child),
        routes: [
          GoRoute(
            path: AppRoutes.adminHome,
            builder: (_, _) => const AdminDashboardView(),
          ),
          GoRoute(
            path: AppRoutes.adminUsers,
            builder: (_, _) => const AdminUsersView(),
          ),
          GoRoute(
            path: AppRoutes.adminProducts,
            builder: (_, _) => const AdminProductsView(),
          ),
          GoRoute(
            path: AppRoutes.adminCategories,
            builder: (_, _) => const AdminCatalogView(),
          ),
          GoRoute(
            path: AppRoutes.adminReports,
            builder: (_, _) => const AdminReportsView(),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.welcome,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: const WelcomeView(),
        ),
      ),
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const SplashView(),
      ),

      GoRoute(
        path: AppRoutes.login,
        pageBuilder: (context, state) => authTransitionPage(
          context: context,
          key: state.pageKey,
          child: LoginView(
            adminOnly: state.uri.queryParameters['mode'] == 'admin',
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.register,
        pageBuilder: (context, state) => authTransitionPage(
          context: context,
          key: state.pageKey,
          child: const RegisterView(),
        ),
      ),
      GoRoute(
        path: AppRoutes.profileSelection,
        // La elección del rol público pertenece al formulario de registro.
        redirect: (_, _) =>
            authViewModel.isAuthenticated ? _modeHome : AppRoutes.register,
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        pageBuilder: (context, state) => authTransitionPage(
          context: context,
          key: state.pageKey,
          child: const ForgotPasswordView(),
        ),
      ),
      GoRoute(
        path: AppRoutes.resetPassword,
        pageBuilder: (context, state) => authTransitionPage(
          context: context,
          key: state.pageKey,
          child: const ResetPasswordView(),
        ),
      ),
      GoRoute(
        path: AppRoutes.emailConfirmed,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: const EmailConfirmedView(),
        ),
      ),
      GoRoute(
        path: AppRoutes.publicProducerProfile,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: PublicProducerProfileView(
            producerId: state.pathParameters['producerId']!,
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.assistant,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: const AssistantView(),
        ),
      ),
      GoRoute(
        path: AppRoutes.profile,
        redirect: (context, state) => AppRoutes.profileData,
      ),
      GoRoute(
        path: AppRoutes.publicLocation,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: authViewModel.isAdminProducerMode
              ? const _PendingProducerAction(title: 'Mi ubicación comercial')
              : const PublicLocationEditView(),
        ),
      ),
      // Los recorridos privados conservan la restricción del rol productor.
      GoRoute(
        path: AppRoutes.visitRequests,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: VisitRequestsView(
            requestId: state.uri.queryParameters['solicitud'],
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.frequentPoints,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: const FrequentPointsView(),
        ),
      ),
      GoRoute(
        path: AppRoutes.newFrequentPoint,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: FrequentPointCreateView(
            coordinates: state.extra is LatLng ? state.extra as LatLng : null,
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.journeyPlanner,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: JourneyPlannerView(
            initialPoint: state.extra is LatLng ? state.extra as LatLng : null,
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.producerReports,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: ProducerReportsView(
            key: ValueKey(authViewModel.currentUser?.id),
            owner: authViewModel.currentUser?.id ?? '',
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.producerRoutes,
        redirect: (_, state) => state.uri.queryParameters['crear'] == '1'
            ? AppRoutes.journeyPlanner
            : null,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: ProducerRoutesView(
            initialPoint: state.extra is LatLng ? state.extra as LatLng : null,
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.profileOrders,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: const ProfileOrdersView(),
        ),
      ),
      // Mis pedidos ya está sobre el shell principal. Abre el chat en la
      // raíz para conservar Atrás sin apilar otra página del mismo shell.
      GoRoute(
        path: AppRoutes.profileOrderChat,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: ChatRoomView(
            roomId: state.pathParameters['roomId']!,
            readOnly: authViewModel.isAdminProducerMode,
            standalone: true,
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.profileFavorites,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: const FavoritesView(),
        ),
      ),
      GoRoute(
        path: AppRoutes.profileData,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: const ProfileDataView(),
        ),
      ),
      GoRoute(
        path: AppRoutes.profileNotifications,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: const ProfileNotificationsView(),
        ),
      ),
      GoRoute(
        path: AppRoutes.profileSecurity,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: const ProfileSecurityView(),
        ),
      ),
      GoRoute(
        path: AppRoutes.profileSupport,
        pageBuilder: (context, state) => _fadeTransition(
          context: context,
          state: state,
          child: const ProfileSupportView(),
        ),
      ),

      StatefulShellRoute(
        builder: (context, state, navigationShell) {
          return MainNavigationView(
            navigationShell: navigationShell,
            locationPath: state.uri.path,
          );
        },
        navigatorContainerBuilder: (context, navigationShell, children) =>
            ModuleBranchContainer(
              navigationShell: navigationShell,
              children: children,
            ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (context, state) => const HomeView(),
              ),
            ],
          ),

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.products,
                builder: (context, state) => ProductsCatalogView(
                  initialQuery: state.uri.queryParameters['q'] ?? '',
                  initialCategory: state.uri.queryParameters['category'],
                  initialMine: state.uri.queryParameters['mine'] == 'true',
                  initialProductIds: ProductResultFilter.parse(
                    state.uri.queryParameters['results'],
                  ),
                ),
                routes: [
                  GoRoute(
                    path: 'create',
                    // Las pantallas completas comparten stack con el perfil público.
                    parentNavigatorKey: _rootNavigatorKey,
                    pageBuilder: (context, state) => _fadeTransition(
                      context: context,
                      state: state,
                      child: authViewModel.isAdminProducerMode
                          ? const _PendingProducerAction(
                              title: 'Publicar producto',
                            )
                          : const ProductCreateView(),
                    ),
                  ),
                  GoRoute(
                    path: ':id',
                    parentNavigatorKey: _rootNavigatorKey,
                    routes: [
                      GoRoute(
                        path: 'edit',
                        parentNavigatorKey: _rootNavigatorKey,
                        pageBuilder: (context, state) => _fadeTransition(
                          context: context,
                          state: state,
                          child: authViewModel.isAdminProducerMode
                              ? const _PendingProducerAction(
                                  title: 'Editar producto',
                                )
                              : ProductEditView(
                                  productId: state.pathParameters['id']!,
                                  informationOnly:
                                      state
                                          .uri
                                          .queryParameters['information'] ==
                                      '1',
                                  quantityOnly:
                                      state.uri.queryParameters['quantity'] ==
                                      '1',
                                ),
                        ),
                      ),
                    ],
                    pageBuilder: (context, state) => _fadeTransition(
                      context: context,
                      state: state,
                      child: ProductDetailView(
                        productId: state.pathParameters['id']!,
                        proposalId: state.uri.queryParameters['propuesta'],
                        phaseTarget: state.extra is PhaseTarget
                            ? state.extra as PhaseTarget
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.map,
                builder: (context, state) => const MapView(),
              ),
            ],
          ),

          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.chatList,
                builder: (context, state) =>
                    ChatListView(readOnly: authViewModel.isAdminProducerMode),
                routes: [
                  GoRoute(
                    path: 'requests',
                    pageBuilder: (context, state) => _fadeTransition(
                      context: context,
                      state: state,
                      child: ChatListView(
                        key: const ValueKey('contact-requests-route'),
                        readOnly: authViewModel.isAdminProducerMode,
                        showRequestsInitially: true,
                      ),
                    ),
                  ),
                  GoRoute(
                    path: ':roomId',
                    parentNavigatorKey: _rootNavigatorKey,
                    pageBuilder: (context, state) => _fadeTransition(
                      context: context,
                      state: state,
                      child: ChatRoomView(
                        standalone: true,
                        roomId: state.pathParameters['roomId']!,
                        requestId: state.uri.queryParameters['solicitud'],
                        readOnly: authViewModel.isAdminProducerMode,
                        purchaseId: state.uri.queryParameters['compra'],
                        negotiationId: state.uri.queryParameters['negociacion'],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],

    errorBuilder: (context, state) => Scaffold(
      appBar: const AgroPageAppBar(
        title: 'Pagina no encontrada',
        showBackButton: false,
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 64,
              color: Colors.grey,
            ),
            const SizedBox(height: 16),
            Text('Ruta no encontrada: ${state.uri}'),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => context.go(AppRoutes.home),
              child: const Text('Ir al inicio'),
            ),
          ],
        ),
      ),
    ),
  );

  static CustomTransitionPage _fadeTransition({
    required BuildContext context,
    required GoRouterState state,
    required Widget child,
  }) {
    final duration = AppDurations.resolve(
      context,
      AppDurations.routeTransition,
    );
    return CustomTransitionPage(
      key: state.pageKey,
      child: child,
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          agroPageTransition(context, animation, child),
    );
  }
}

/// Mantiene navegable un destino cuya escritura depende de RF-ADM06.3.
class _PendingProducerAction extends StatelessWidget {
  const _PendingProducerAction({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AgroPageAppBar(title: title),
    body: const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text(adminCommercialWriteNotice, textAlign: TextAlign.center),
      ),
    ),
  );
}
