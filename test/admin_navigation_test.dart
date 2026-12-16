import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/router/app_router.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_dashboard_view.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_users_view.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_products_view.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_catalog_view.dart';

class _Service extends SupabaseService {
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
  @override
  User? get currentUser => null;
}

class _Auth extends AuthViewModel {
  _Auth(this.role, _Service service)
    : super(
        supabaseService: service,
        profileRepository: ProfileRepository(supabaseService: service),
      );
  final UserRole role;
  @override
  UserRole get selectedRole => role;
  @override
  bool get isAuthenticated => true;
  @override
  bool get isVerifiedAdministrator => role == UserRole.admin;
}

void main() {
  test('identifica los tres roles persistidos', () {
    expect(UserRoleExtension.fromValue('admin'), UserRole.admin);
    expect(UserRoleExtension.fromValue('producer'), UserRole.producer);
    expect(UserRoleExtension.fromValue('buyer'), UserRole.buyer);
  });

  testWidgets('redirige al administrador y navega por sus cuatro secciones', (
    tester,
  ) async {
    final auth = _Auth(UserRole.admin, _Service());
    final router = AppRouter(
      authViewModel: auth,
      initialLocation: AppRoutes.home,
    ).router;
    addTearDown(router.dispose);
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthViewModel>.value(
        value: auth,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AdminDashboardView), findsOneWidget);
    for (final entry in <(String, Type)>[
      ('Usuarios', AdminUsersView),
      ('Productos', AdminProductsView),
      ('Catálogo', AdminCatalogView),
      ('Inicio', AdminDashboardView),
    ]) {
      await tester.tap(find.text(entry.$1).last);
      await tester.pumpAndSettle();
      expect(find.byType(entry.$2), findsOneWidget);
    }
    for (final path in [
      AppRoutes.products,
      AppRoutes.productCreate,
      AppRoutes.map,
      AppRoutes.chatList,
      AppRoutes.profileOrders,
      AppRoutes.publicLocation,
    ]) {
      router.go(path);
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        AppRoutes.adminHome,
      );
    }
  });

  test('impide rutas administrativas a comprador y productor', () {
    for (final role in [UserRole.buyer, UserRole.producer]) {
      for (final path in [
        AppRoutes.adminHome,
        AppRoutes.adminUsers,
        AppRoutes.adminProducts,
        AppRoutes.adminCategories,
      ]) {
        expect(AppRouter.roleRedirect(role, Uri.parse(path)), AppRoutes.home);
      }
    }
    expect(
      AppRouter.roleRedirect(UserRole.buyer, Uri.parse('/products/123/edit')),
      AppRoutes.products,
    );
    expect(
      AppRouter.roleRedirect(UserRole.buyer, Uri.parse('/products?mine=true')),
      AppRoutes.products,
    );
  });
}
