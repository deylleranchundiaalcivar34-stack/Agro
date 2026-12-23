import 'package:proyecto_agro/features/products/data/models/product_phase.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/router/app_router.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_dashboard_view.dart';
import 'package:proyecto_agro/features/auth/data/models/user_profile.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_category.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/products_catalog_view.dart';
import 'package:proyecto_agro/features/profile/presentation/widgets/profile_avatar_action.dart';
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
  Future<String?> getAvatarUrl(String userId) async => null;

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
    'el administrador conserva el rol real y el último perfil de sesión',
    () async {
      await restore('a');
      expect(auth.isVerifiedAdministrator, isTrue);
      final previous = Completer<UserProfile?>();
      profiles.delayed = previous.future;
      service.change('a');
      profiles.delayed = null;
      service.change('buyer');
      await Future<void>.delayed(Duration.zero);
      previous.complete(
        const UserProfile(
          id: 'a',
          firstName: 'A',
          lastName: '',
          email: '',
          role: 'admin',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(auth.profile?.id, 'buyer');
      expect(auth.isVerifiedAdministrator, isFalse);
      expect(auth.selectedRole, UserRole.buyer);
    },
  );

  test(
    'la supervisión acepta solo administración y no abre rutas comerciales',
    () {
      for (final path in [
        AppRoutes.home,
        AppRoutes.products,
        AppRoutes.productCreate,
        AppRoutes.map,
        AppRoutes.profileOrders,
        AppRoutes.contactRequests,
        '/chat/conversacion',
      ]) {
        expect(
          AppRouter.roleRedirect(UserRole.admin, Uri.parse(path)),
          AppRoutes.adminHome,
        );
      }
      for (final path in [
        AppRoutes.adminProducerPreview,
        AppRoutes.adminPreviewProduct('lote-1'),
        AppRoutes.adminReports,
      ]) {
        expect(AppRouter.roleRedirect(UserRole.admin, Uri.parse(path)), isNull);
        for (final role in [UserRole.buyer, UserRole.producer]) {
          expect(AppRouter.roleRedirect(role, Uri.parse(path)), AppRoutes.home);
        }
      }
    },
  );

  testWidgets(
    'el menú entra y sale de la vista pública sin cambiar sesión ni leer publicaciones propias',
    (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await restore('a');
      final original = service.session;
      final requestsAfterHydration = service.clientRequests;
      final repo = _Products(service);
      final vm = ProductsViewModel(productsRepository: repo);
      addTearDown(vm.dispose);
      final router = AppRouter(
        authViewModel: auth,
        initialLocation: AppRoutes.adminHome,
      ).router;
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthViewModel>.value(value: auth),
            ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AdminDashboardView), findsOneWidget);
      await tester.tap(find.byType(ProfileAvatarAction));
      await tester.pumpAndSettle();
      expect(find.text('MODO ACTIVO'), findsOneWidget);
      expect(auth.adminMode, AdminNavigationMode.administrator);
      expect(find.text('Mis publicaciones'), findsNothing);
      await tester.tap(find.text('Vista previa del productor'));
      await tester.pumpAndSettle();
      expect(find.byType(ProductsCatalogView), findsOneWidget);
      expect(find.text('Solo consulta'), findsOneWidget);
      expect(find.text('Mapa'), findsOneWidget);
      expect(find.text('Publicar producto'), findsNothing);
      expect(find.text('Chat'), findsNothing);
      expect(repo.ownReads, 0);
      expect(profiles.writes, 0);
      expect(service.clientRequests, requestsAfterHydration);
      expect(service.session, same(original));
      expect(auth.selectedRole, UserRole.admin);

      await tester.tap(find.text('Administración'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminDashboardView), findsOneWidget);
    },
  );
}
