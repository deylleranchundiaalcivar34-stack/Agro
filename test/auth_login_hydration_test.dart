import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/data/models/user_profile.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/auth/presentation/views/login_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/features/profile/data/services/local_biometric_lock.dart';
import 'package:proyecto_agro/features/profile/presentation/widgets/biometric_lock_gate.dart';

// Controla el orden del evento de Auth y utiliza el inicio de sesión real del ViewModel.
class _LoginService extends SupabaseService {
  _LoginService(bool invalidCredentials)
    : client = _LoginClient(_LoginAuth(invalidCredentials));

  @override
  final _LoginClient client;
  final events = StreamController<AuthState>.broadcast(sync: true);
  @override
  Stream<AuthState> get authStateChanges => events.stream;
}

class _LoginClient extends Fake implements SupabaseClient {
  _LoginClient(this.auth);
  @override
  final _LoginAuth auth;
}

class _LoginAuth extends Fake implements GoTrueClient {
  _LoginAuth(this.invalidCredentials);
  final bool invalidCredentials;

  @override
  Session? currentSession;
  @override
  User? get currentUser => currentSession?.user;

  @override
  Future<AuthResponse> signInWithPassword({
    String? email,
    String? phone,
    required String password,
    String? captchaToken,
  }) async {
    if (invalidCredentials) {
      throw const AuthException('Invalid login credentials');
    }
    final user = User(
      id: 'cuenta-de-prueba',
      aud: 'authenticated',
      createdAt: '',
      appMetadata: {},
      userMetadata: {},
    );
    currentSession = Session(
      accessToken: 'simulado',
      tokenType: 'bearer',
      user: user,
    );
    return AuthResponse(session: currentSession, user: user);
  }
}

class _PendingProfiles extends ProfileRepository {
  _PendingProfiles(SupabaseService service) : super(supabaseService: service);
  @override
  Future<String?> getAvatarUrl(String userId) async => null;
  final requests = <Completer<UserProfile?>>[];

  @override
  Future<UserProfile?> getCurrentProfile({bool includeAvatar = false}) {
    final request = Completer<UserProfile?>();
    requests.add(request);
    return request.future;
  }
}

class _Lock extends LocalBiometricLock {
  String? account;
  final prompts = <Completer<bool>>[];

  @override
  String? get userId => account;
  @override
  bool get loaded => true;
  @override
  bool get enabled => account != null;
  @override
  Future<void> loadForUser(String? userId) async {
    account = userId;
    notifyListeners();
  }

  @override
  Future<bool> authenticate() {
    final response = Completer<bool>();
    prompts.add(response);
    return response.future;
  }
}

void main() {
  testWidgets(
    'un desbloqueo tardío no valida la cuenta que acaba de iniciar sesión',
    (tester) async {
      final service = _LoginService(false);
      final profiles = _PendingProfiles(service);
      final auth = AuthViewModel(
        supabaseService: service,
        profileRepository: profiles,
      );
      final lock = _Lock();
      addTearDown(() async {
        auth.dispose();
        lock.dispose();
        await service.events.close();
      });

      void authenticateAs(String id) {
        final user = User(
          id: id,
          aud: 'authenticated',
          createdAt: '',
          appMetadata: {},
          userMetadata: {},
        );
        final session = Session(
          accessToken: 'simulado',
          tokenType: 'bearer',
          user: user,
        );
        service.client.auth.currentSession = session;
        service.events.add(AuthState(AuthChangeEvent.signedIn, session));
        profiles.requests.last.complete(
          UserProfile(
            id: id,
            firstName: 'Cuenta',
            lastName: '',
            email: '',
            role: 'buyer',
          ),
        );
      }

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthViewModel>.value(value: auth),
            ChangeNotifierProvider<LocalBiometricLock>.value(value: lock),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: BiometricLockGate(child: Text('Cuenta activa')),
            ),
          ),
        ),
      );
      authenticateAs('primera');
      await tester.pumpAndSettle();
      expect(lock.prompts, hasLength(1));
      expect(find.text('Desbloquear'), findsOneWidget);

      authenticateAs('segunda');
      await tester.pumpAndSettle();
      lock.prompts.first.complete(true);
      await tester.pumpAndSettle();
      expect(auth.profile?.id, 'segunda');
      expect(find.text('Desbloquear'), findsOneWidget);

      await tester.tap(find.text('Desbloquear'));
      await tester.pump();
      expect(lock.prompts, hasLength(2));
      lock.prompts.last.complete(true);
      await tester.pumpAndSettle();
      expect(find.text('Desbloquear'), findsNothing);
    },
  );

  testWidgets('sin sesión no consulta perfil ni abre una cuenta', (
    tester,
  ) async {
    final service = _LoginService(false);
    final profiles = _PendingProfiles(service);
    final auth = AuthViewModel(
      supabaseService: service,
      profileRepository: profiles,
    );
    addTearDown(() async {
      auth.dispose();
      await service.events.close();
    });
    await auth.initialLoad;
    await auth.restoreSession();
    expect(profiles.requests, isEmpty);
    expect(auth.status, AuthStatus.unauthenticated);
  });
  for (final role in UserRole.values) {
    testWidgets(
      'recupera la sesión existente de ${role.name} sin duplicar consultas',
      (tester) async {
        final service = _LoginService(false);
        await service.client.auth.signInWithPassword(
          email: 'test@example.invalid',
          password: 'simulada',
        );
        final profiles = _PendingProfiles(service);
        final auth = AuthViewModel(
          supabaseService: service,
          profileRepository: profiles,
        );
        addTearDown(() async {
          auth.dispose();
          await service.events.close();
        });
        final restored = auth.restoreSession();
        expect(profiles.requests, hasLength(1));
        profiles.requests.single.complete(
          UserProfile(
            id: service.currentUser!.id,
            firstName: 'Prueba',
            lastName: '',
            email: '',
            role: role.value,
          ),
        );
        await restored;
        await auth.initialLoad;
        expect(auth.isAuthenticated, isTrue);
        expect(auth.selectedRole, role);
        await auth.restoreSession();
        expect(profiles.requests, hasLength(1));
      },
    );
  }
  Future<(AuthViewModel, _LoginService, _PendingProfiles)> submit(
    WidgetTester tester, {
    bool adminOnly = false,
    bool invalidCredentials = false,
  }) async {
    final service = _LoginService(invalidCredentials);
    final profiles = _PendingProfiles(service);
    final auth = AuthViewModel(
      supabaseService: service,
      profileRepository: profiles,
    );
    final router = GoRouter(
      initialLocation: AppRoutes.login,
      routes: [
        GoRoute(
          path: AppRoutes.login,
          builder: (_, _) => LoginView(adminOnly: adminOnly),
        ),
        GoRoute(
          path: AppRoutes.home,
          redirect: (_, _) =>
              auth.selectedRole == UserRole.admin ? AppRoutes.adminHome : null,
          builder: (_, _) => const Scaffold(body: Text('Inicio de mercado')),
        ),
        GoRoute(
          path: AppRoutes.adminHome,
          builder: (_, _) =>
              const Scaffold(body: Text('Inicio administrativo')),
        ),
      ],
    );
    addTearDown(() async {
      router.dispose();
      auth.dispose();
      await service.events.close();
    });
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthViewModel>.value(
        value: auth,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, 'prueba@example.invalid');
    await tester.enterText(fields.last, 'clave-simulada');
    final button = find.widgetWithText(
      FilledButton,
      adminOnly ? 'Verificar acceso' : 'Ingresar',
    );
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    return (auth, service, profiles);
  }

  for (final (role, adminOnly) in [
    for (final role in UserRole.values) (role, false),
    (UserRole.admin, true),
  ]) {
    testWidgets(
      'inicio de sesión ${role.name} con evento de Auth solapado (adminOnly=$adminOnly)',
      (tester) async {
        final (auth, service, profiles) = await submit(
          tester,
          adminOnly: adminOnly,
        );
        expect(profiles.requests, hasLength(1));
        final session = service.client.auth.currentSession!;
        service.events.add(AuthState(AuthChangeEvent.signedIn, session));
        profiles.requests.first.complete(
          UserProfile(
            id: session.user.id,
            firstName: 'Cuenta',
            lastName: 'de prueba',
            email: '',
            role: role.value,
          ),
        );
        await tester.pump();
        expect(find.text('No se pudo iniciar sesion.'), findsNothing);
        expect(profiles.requests, hasLength(1));
        await tester.pumpAndSettle();
        expect(
          find.text(
            role == UserRole.admin
                ? 'Inicio administrativo'
                : 'Inicio de mercado',
          ),
          findsOneWidget,
        );
        expect(auth.selectedRole, role);
        expect(auth.isVerifiedAdministrator, role == UserRole.admin);
        expect(auth.canSwitchAdminMode, role == UserRole.admin);
        expect(auth.isAdminProducerMode, isFalse);
        if (role == UserRole.admin) {
          expect(auth.switchAdminMode(AdminNavigationMode.producer), isTrue);
          expect(auth.selectedRole, UserRole.admin);
          expect(service.client.auth.currentSession, same(session));
        }
      },
    );
  }

  testWidgets('muestra el error real de credenciales', (tester) async {
    final (auth, _, profiles) = await submit(tester, invalidCredentials: true);
    await tester.pumpAndSettle();
    expect(find.text('Correo o contrasena incorrectos.'), findsOneWidget);
    expect(auth.isAuthenticated, isFalse);
    expect(profiles.requests, isEmpty);
  });

  testWidgets('muestra el error real si el perfil no puede cargarse', (
    tester,
  ) async {
    final (auth, _, profiles) = await submit(tester);
    profiles.requests.single.completeError(StateError('fallo simulado'));
    await tester.pumpAndSettle();
    expect(
      find.text('No se pudo cargar tu perfil. Verifica tu conexion.'),
      findsOneWidget,
    );
    expect(auth.isAuthenticated, isFalse);
  });
}
