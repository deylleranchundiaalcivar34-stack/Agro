import 'package:proyecto_agro/features/products/data/models/product_phase.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/router/app_router.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_dashboard_view.dart';
import 'package:proyecto_agro/features/auth/data/models/user_profile.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/home/presentation/views/home_view.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_category.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/products_catalog_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_create_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_edit_view.dart';
import 'package:proyecto_agro/features/profile/presentation/widgets/account_navigation_drawer.dart';
import 'package:proyecto_agro/features/profile/presentation/widgets/profile_avatar_action.dart';
import 'package:proyecto_agro/features/weather/presentation/widgets/weather_summary_card.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Simula las notificaciones de Auth y falla si una transición intenta usar el cliente.
class _SessionService extends SupabaseService {
  final events = StreamController<AuthState>.broadcast(sync: true);
  Session? session;
  int clientRequests = 0;

  @override
  SupabaseClient get client {
    clientRequests++;
    throw StateError('El selector no debe invocar Supabase.');
  }

  @override
  User? get currentUser => session?.user;

  @override
  Stream<AuthState> get authStateChanges => events.stream;

  void restore(String id) {
    session = Session(
      accessToken: 'simulado',
      tokenType: 'bearer',
      user: User(
        id: id,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '',
      ),
    );
  }

  void change(String? id) {
    if (id == null) {
      session = null;
    } else {
      restore(id);
    }
    events.add(
      AuthState(
        id == null ? AuthChangeEvent.signedOut : AuthChangeEvent.signedIn,
        session,
      ),
    );
  }
}

class _Profiles extends ProfileRepository {
  _Profiles(this.service) : super(supabaseService: service);

  final _SessionService service;
  final roles = {
    'a': 'admin',
    'b': 'admin',
    'buyer': 'buyer',
    'producer': 'producer',
  };
  Future<UserProfile?>? delayed;
  int writes = 0;

  @override
  Future<UserProfile?> getCurrentProfile({bool includeAvatar = false}) async {
    if (delayed case final pending?) return pending;
    final id = service.currentUser!.id;
    return UserProfile(
      id: id,
      firstName: 'Cuenta $id',
      lastName: '',
      email: '',
      role: roles[id]!,
    );
  }

  @override
  Future<UserProfile> updateCurrentRole(String role) async {
    writes++;
    throw StateError('El selector no debe modificar el tipo de cuenta.');
  }
}

class _Products extends ProductsRepository {
  _Products(SupabaseService service) : super(supabaseService: service);
  int ownReads = 0;

  @override
  Future<List<AgriculturalProduct>> getPublishedProducts() async => [];

  @override
  Future<List<AgriculturalProduct>> getCataloguePage({
    int offset = 0,
    String query = '',
    String? category,
    ProductPhase? phase,
    String? excludedProducer,
    List<String>? productIds,
  }) async => [];

  @override
  Future<List<AgriculturalCategory>> getCategories() async => [];

  @override
  Future<List<AgriculturalProduct>> getMyProducts() async {
    ownReads++;
    return [];
  }

  @override
  Future<AgriculturalProduct?> getProduct(String productId) async => null;
}

void main() {
  late _SessionService service;
  late _Profiles profiles;
  late AuthViewModel auth;

  Future<void> restore(String id) async {
    service = _SessionService()..restore(id);
    profiles = _Profiles(service);
    auth = AuthViewModel(supabaseService: service, profileRepository: profiles);
    addTearDown(() async {
      auth.dispose();
      await service.events.close();
    });
    await auth.initialLoad;
  }

  test(
    'restaura por defecto en Administración y cambia con la misma sesión y rol',
    () async {
      await restore('a');
      expect(auth.adminMode, AdminNavigationMode.administrator);
      final session = service.session;
      final requestsAfterHydration = service.clientRequests;
      final profile = auth.profile;
      expect(auth.switchAdminMode(AdminNavigationMode.producer), isTrue);
      expect(auth.showsProducerNavigation, isTrue);
      expect(auth.selectedRole, UserRole.admin);
      expect(auth.profile, same(profile));
      expect(service.session, same(session));
      expect(auth.switchAdminMode(AdminNavigationMode.administrator), isTrue);
      expect(auth.showsProducerNavigation, isFalse);
      auth.setRole(UserRole.producer);
      expect(await auth.updateUserRole(UserRole.producer), isFalse);
      expect(auth.selectedRole, UserRole.admin);
      expect(profiles.writes, 0);
      expect(service.clientRequests, requestsAfterHydration);
    },
  );

  test('conserva el modo al renovar la cuenta y lo reinicia al salir o cambiar de cuenta', () async {
    await restore('a');
    auth.switchAdminMode(AdminNavigationMode.producer);
    service.events.add(
      AuthState(AuthChangeEvent.tokenRefreshed, service.session),
    );
    await Future<void>.delayed(Duration.zero);
    expect(auth.isAdminProducerMode, isTrue);
    service.change('b');
    await Future<void>.delayed(Duration.zero);
    expect(auth.currentUser?.id, 'b');
    expect(auth.adminMode, AdminNavigationMode.administrator);
    auth.switchAdminMode(AdminNavigationMode.producer);
    service.change(null);
    expect(auth.canSwitchAdminMode, isFalse);
    expect(auth.adminMode, AdminNavigationMode.administrator);
    service.change('a');
    await Future<void>.delayed(Duration.zero);
    expect(auth.adminMode, AdminNavigationMode.administrator);
  });

  test(
    'ignora la hidratación tardía y borra el modo al perder el rol',
    () async {
      await restore('a');
      auth.switchAdminMode(AdminNavigationMode.producer);
      final oldProfile = auth.profile!;
      final pending = Completer<UserProfile?>();
      profiles.delayed = pending.future;
      service.events.add(
        AuthState(AuthChangeEvent.tokenRefreshed, service.session),
      );
      service.change(null);
      profiles.delayed = null;
      service.change('b');
      pending.complete(oldProfile);
      await Future<void>.delayed(Duration.zero);
      expect(auth.profile?.id, 'b');
      expect(auth.adminMode, AdminNavigationMode.administrator);
      auth.switchAdminMode(AdminNavigationMode.producer);
      profiles.roles['b'] = 'buyer';
      service.events.add(
        AuthState(AuthChangeEvent.userUpdated, service.session),
      );
      await Future<void>.delayed(Duration.zero);
      expect(auth.selectedRole, UserRole.buyer);
      expect(auth.isAdminProducerMode, isFalse);
    },
  );

  for (final role in ['buyer', 'producer']) {
    testWidgets('$role conserva su navegación y carece de selector', (
      tester,
    ) async {
      await restore(role);
      expect(auth.switchAdminMode(AdminNavigationMode.producer), isFalse);
      expect(auth.showsProducerNavigation, role == 'producer');
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthViewModel>.value(
          value: auth,
          child: const MaterialApp(
            home: Scaffold(body: AccountNavigationDrawer()),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey(AdminNavigationMode.producer)),
        findsNothing,
      );
      expect(find.text('Mis pedidos'), findsOneWidget);
      expect(
        find.text('Mis publicaciones'),
        role == 'producer' ? findsOneWidget : findsNothing,
      );
    });
  }

  test('las rutas incompatibles convergen al inicio y el modo nunca da acceso administrativo', () {
    const producerMode = AdminNavigationMode.producer;
    for (final role in UserRole.values) {
      const expected = AppRoutes.home;
      expect(
        AppRouter.roleRedirect(
          role,
          Uri.parse(AppRoutes.adminUsers),
          mode: producerMode,
        ),
        expected,
      );
      expect(
        AppRouter.roleRedirect(role, Uri.parse(expected), mode: producerMode),
        isNull,
      );
    }
    for (final path in [
      AppRoutes.products,
      AppRoutes.map,
      AppRoutes.chatList,
      AppRoutes.contactRequests,
      '/chat/123',
      '/products?mine=true',
    ]) {
      expect(
        AppRouter.roleRedirect(UserRole.admin, Uri.parse(path)),
        AppRoutes.adminHome,
      );
      expect(
        AppRouter.roleRedirect(
          UserRole.admin,
          Uri.parse(path),
          mode: producerMode,
        ),
        isNull,
      );
    }
    expect(
      AppRouter.roleRedirect(
        UserRole.admin,
        Uri.parse(AppRoutes.profileSelection),
      ),
      AppRoutes.adminHome,
    );
    expect(
      AppRouter.roleRedirect(
        UserRole.admin,
        Uri.parse(AppRoutes.profileSelection),
        mode: producerMode,
      ),
      AppRoutes.home,
    );
  });

  testWidgets(
    'el menú cambia de shell y Atrás no recupera la interfaz anterior',
    (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await restore('a');
      final requestsAfterHydration = service.clientRequests;
      final repo = _Products(service);
      final products = ProductsViewModel(productsRepository: repo);
      final router = AppRouter(
        authViewModel: auth,
        initialLocation: AppRoutes.home,
      ).router;
      addTearDown(products.dispose);
      addTearDown(router.dispose);
      // Inicio puede seguir animando una carga independiente de la navegación.
      Future<void> renderNavigation() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
      }

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthViewModel>.value(value: auth),
            ChangeNotifierProvider<ProductsViewModel>.value(value: products),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await renderNavigation();
      expect(find.byType(AdminDashboardView), findsOneWidget);
      expect(find.text('Catálogo'), findsOneWidget);

      Future<void> openMenu() async {
        await tester.tap(
          find
              .descendant(
                of: find.byType(ProfileAvatarAction),
                matching: find.byType(IconButton),
              )
              .first,
        );
        await renderNavigation();
      }

      await openMenu();
      final adminChip = find.byKey(
        const ValueKey(AdminNavigationMode.administrator),
      );
      final producerChip = find.byKey(
        const ValueKey(AdminNavigationMode.producer),
      );
      expect(tester.widget<ChoiceChip>(adminChip).selected, isTrue);
      expect(find.text('Mis publicaciones'), findsNothing);
      await tester.tap(producerChip);
      await renderNavigation();
      expect(find.byType(HomeView), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byType(WeatherSummaryCard),
        200,
        scrollable: find
            .descendant(
              of: find.byType(HomeView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.byType(WeatherSummaryCard), findsOneWidget);
      expect(find.byType(AccountNavigationDrawer).hitTestable(), findsNothing);
      expect(find.text('Comprar'), findsWidgets);
      expect(find.byType(AdminDashboardView), findsNothing);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.add_rounded).last,
            )
            .onPressed,
        isNull,
      );

      await openMenu();
      expect(tester.widget<ChoiceChip>(producerChip).selected, isTrue);
      expect(find.text('Administrador'), findsWidgets);
      final publications = find.text('Mis publicaciones');
      await tester.scrollUntilVisible(
        publications,
        160,
        scrollable: find.descendant(
          of: find.byType(AccountNavigationDrawer),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(publications);
      await renderNavigation();
      expect(find.byType(ProductsCatalogView), findsOneWidget);
      expect(repo.ownReads, greaterThan(0));
      expect(find.text(adminCommercialWriteNotice), findsOneWidget);
      expect(find.text('Crear primera publicacion'), findsNothing);

      for (final path in [AppRoutes.productCreate, '/products/123/edit']) {
        router.go(path);
        await renderNavigation();
        expect(find.text(adminCommercialWriteNotice), findsWidgets);
        expect(find.byType(ProductCreateView), findsNothing);
        expect(find.byType(ProductEditView), findsNothing);
      }
      router.go(AppRoutes.adminUsers);
      await renderNavigation();
      expect(find.byType(HomeView), findsOneWidget);
      await openMenu();
      await tester.tap(adminChip);
      await renderNavigation();
      expect(find.byType(AdminDashboardView), findsOneWidget);
      await tester.binding.handlePopRoute();
      await renderNavigation();
      expect(
        GoRouter.of(tester.element(find.byType(AdminDashboardView)))
            .routeInformationProvider
            .value
            .uri
            .path,
        AppRoutes.adminHome,
      );
      expect(auth.selectedRole, UserRole.admin);
      expect(profiles.writes, 0);
      expect(service.clientRequests, requestsAfterHydration);
    },
  );
}
