import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/profile/presentation/views/profile_data_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Simula PostgREST para verificar los cuerpos enviados por el repositorio real.
class _ProfileService extends SupabaseService {
  _ProfileService(String initialRole) : role = initialRole {
    client = SupabaseClient(
      'https://example.supabase.co',
      'test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(_respond),
    );
  }

  @override
  late final SupabaseClient client;
  final events = StreamController<AuthState>.broadcast(sync: true);
  final writes = <http.Request>[];
  String role;
  bool deny = false;
  Completer<void>? pendingSave;
  User? user = const User(
    id: 'cuenta-sintetica',
    aud: 'authenticated',
    createdAt: '',
    appMetadata: {},
    userMetadata: {},
  );

  @override
  User? get currentUser => user;
  @override
  Stream<AuthState> get authStateChanges => events.stream;

  Future<http.Response> _respond(http.Request request) async {
    final resource = request.url.pathSegments.last;
    final write = request.method != 'GET';
    if (write) writes.add(request);
    if (write && deny) {
      return http.Response(
        '{"code":"42501","message":"denegado"}',
        403,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    }

    if (resource == 'agro_cambiar_tipo_propio') {
      final args = jsonDecode(request.body) as Map<String, dynamic>;
      role = args['p_tipo'] as String;
    }
    if (resource == 'usuarios' && write) await pendingSave?.future;
    final row = <String, dynamic>{
      'id_usuario': 'cuenta-sintetica',
      'nombres': 'Nombre',
      'apellidos': 'Apellido',
      'nombre_empresa': 'Finca',
      'correo_electronico': 'perfil@example.test',
      'tipos_usuario': {'nombre_tipo': role},
      if (resource == 'usuarios' && write)
        ...(jsonDecode(request.body) as Map<String, dynamic>),
    };
    final Object payload = switch (resource) {
      'usuarios' => write ? row : [row],
      'agro_cambiar_tipo_propio' => row,
      'perfiles_contacto_privados' => [],
      'perfiles_contacto_publicos' =>
        write ? jsonDecode(request.body) as Object : [],
      _ => throw StateError('Recurso inesperado: ${request.url.path}'),
    };
    return http.Response(
      jsonEncode(payload),
      200,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }
}

void main() {
  Future<(AuthViewModel, _ProfileService)> session(
    String role, {
    bool? enableAdminEditing,
  }) async {
    final service = _ProfileService(role);
    final repo = ProfileRepository(supabaseService: service);
    final auth = enableAdminEditing == null
        ? AuthViewModel(supabaseService: service, profileRepository: repo)
        : AuthViewModel(
            supabaseService: service,
            profileRepository: repo,
            adminProfileEditingEnabled: enableAdminEditing,
          );
    addTearDown(() async {
      auth.dispose();
      await service.events.close();
      await service.client.dispose();
    });
    await auth.initialLoad;
    expect(auth.isAuthenticated, isTrue);
    return (auth, service);
  }

  Future<void> showProfile(
    WidgetTester tester,
    AuthViewModel auth,
    _ProfileService service,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: MaterialApp(home: ProfileDataView(supabaseService: service)),
      ),
    );
    await tester.pumpAndSettle();
  }

  const saveLabel = 'Guardar perfil';

  testWidgets('el perfil administrativo sigue cerrado por defecto', (
    tester,
  ) async {
    final (auth, service) = (await tester.runAsync(() => session('admin')))!;
    await showProfile(tester, auth, service);
    final save = find.widgetWithText(FilledButton, saveLabel);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(service.writes, isEmpty);
  });

  for (final mode in AdminNavigationMode.values) {
    testWidgets('el administrador edita su perfil en modo ${mode.name}', (
      tester,
    ) async {
      final (auth, service) = (await tester.runAsync(
        () => session('admin', enableAdminEditing: true),
      ))!;
      auth.switchAdminMode(mode);
      await showProfile(tester, auth, service);
      expect(find.text('Tipo de cuenta: Administrador'), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<UserRole>), findsNothing);

      final names = find.widgetWithText(TextFormField, 'Nombres');
      await tester.ensureVisible(names);
      await tester.enterText(names, 'Nombre nuevo');
      final save = find.widgetWithText(FilledButton, saveLabel);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(auth.profile?.firstName, 'Nombre nuevo');
      expect(auth.selectedRole, UserRole.admin);
      expect(auth.profile?.role, 'admin');
      expect(auth.adminMode, mode);
      expect(auth.currentUser, same(service.user));
      expect(auth.isAuthenticated, isTrue);
      expect(service.writes.first.method, 'PATCH');
      expect(
        service.writes.first.url.queryParameters['id_usuario'],
        'eq.cuenta-sintetica',
      );
      expect(jsonDecode(service.writes.first.body), {
        'nombres': 'Nombre nuevo',
        'apellidos': 'Apellido',
        'nombre_empresa': 'Finca',
      });
      expect(service.writes, hasLength(3));
      expect(await auth.updateUserRole(UserRole.buyer), isFalse);
      expect(service.writes, hasLength(3));
    });
  }

  for (final role in [UserRole.buyer, UserRole.producer]) {
    test(
      'el perfil ${role.name} guarda y usa la RPC para cambiar de tipo',
      () async {
        final (auth, service) = await session(role.value);
        expect(
          await auth.updateProfileData(
            firstName: ' Nuevo ',
            lastName: ' Apellido ',
            companyName: '',
          ),
          isTrue,
        );
        expect(jsonDecode(service.writes.single.body), {
          'nombres': 'Nuevo',
          'apellidos': 'Apellido',
          'nombre_empresa': null,
        });
        final destination = role == UserRole.buyer
            ? UserRole.producer
            : UserRole.buyer;
        expect(await auth.updateUserRole(destination), isTrue);
        final request = service.writes.last;
        expect(request.url.path, endsWith('/rpc/agro_cambiar_tipo_propio'));
        expect(jsonDecode(request.body), {'p_tipo': destination.value});
        expect(auth.selectedRole, destination);
        expect(auth.isAuthenticated, isTrue);
      },
    );
  }

  test(
    'las denegaciones de PostgREST conservan sesión, perfil y modo',
    () async {
      final (admin, adminService) = await session(
        'admin',
        enableAdminEditing: true,
      );
      admin.switchAdminMode(AdminNavigationMode.producer);
      adminService.deny = true;
      expect(
        await admin.updateProfileData(
          firstName: 'Nuevo',
          lastName: 'Apellido',
          companyName: '',
        ),
        isFalse,
      );
      expect(admin.errorMessage, contains('no tiene permiso'));
      expect(admin.isAdminProducerMode, isTrue);
      expect(admin.profile?.firstName, 'Nombre');

      final (buyer, buyerService) = await session('buyer');
      buyerService.deny = true;
      expect(await buyer.updateUserRole(UserRole.producer), isFalse);
      expect(buyer.errorMessage, contains('no tiene permiso'));
      expect(buyer.selectedRole, UserRole.buyer);
      expect(buyer.isAuthenticated, isTrue);
    },
  );

  test(
    'una respuesta tardía al guardar no restaura una sesión cerrada',
    () async {
      final (auth, service) = await session('admin', enableAdminEditing: true);
      service.pendingSave = Completer<void>();
      final saving = auth.updateProfileData(
        firstName: 'Nuevo',
        lastName: 'Apellido',
        companyName: '',
      );
      service.user = null;
      service.events.add(const AuthState(AuthChangeEvent.signedOut, null));
      service.pendingSave!.complete();
      expect(await saving, isFalse);
      expect(auth.profile, isNull);
      expect(auth.isAuthenticated, isFalse);
    },
  );
}
