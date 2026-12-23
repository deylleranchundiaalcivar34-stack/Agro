import '../../../../core/constants/agro_icons.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../profile/presentation/widgets/profile_avatar_action.dart';
import '../../../profile/presentation/widgets/profile_notifications_action.dart';

/// Mantiene los accesos administrativos y el menú de cuenta compartido.
class AdminNavigation extends StatelessWidget {
  const AdminNavigation({
    super.key,
    required this.location,
    required this.child,
  });
  final String location;
  final Widget child;

  static const routes = [
    AppRoutes.adminHome,
    AppRoutes.adminUsers,
    AppRoutes.adminProducts,
    AppRoutes.adminCategories,
  ];
  static const labels = ['Inicio', 'Usuarios', 'Productos', 'Catálogo'];

  @override
  Widget build(BuildContext context) {
    final index = routes.indexOf(location);
    final reports = location == AppRoutes.adminReports;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AgroPageAppBar(
        title: reports
            ? 'Reportes'
            : index == 0
            ? 'Agro+ Administración'
            : labels[index < 0 ? 0 : index],
        showBackButton: reports,
        actions: const [ProfileNotificationsAction(), ProfileAvatarAction()],
      ),
      body: child,
      bottomNavigationBar: reports
          ? null
          : SafeArea(
              top: false,
              child: NavigationBar(
                selectedIndex: index < 0 ? 0 : index,
                onDestinationSelected: (value) => context.go(routes[value]),
                backgroundColor: AppColors.surface,
                indicatorColor: AppColors.primarySurface,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home_rounded),
                    label: 'Inicio',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.people_outline),
                    selectedIcon: Icon(Icons.people),
                    label: 'Usuarios',
                  ),
                  NavigationDestination(
                    icon: Icon(AgroIcons.products),
                    selectedIcon: Icon(Icons.grid_view_rounded),
                    label: 'Productos',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.category_outlined),
                    selectedIcon: Icon(Icons.category),
                    label: 'Catálogo',
                  ),
                ],
              ),
            ),
    );
  }
}
