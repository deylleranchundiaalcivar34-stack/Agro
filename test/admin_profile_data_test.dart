import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/data/models/user_profile.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/profile/presentation/views/profile_data_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _SessionService extends SupabaseService {
  @override
  User get currentUser => const User(
    id: 'admin',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '',
  );

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
}

class _AdminProfiles extends ProfileRepository {
  _AdminProfiles(SupabaseService service) : super(supabaseService: service);

  int adminWrites = 0;
  int commercialWrites = 0;

  @override
  Future<UserProfile> getCurrentProfile({bool includeAvatar = false}) async =>
      const UserProfile(
        id: 'admin',
        firstName: 'Elena',
        lastName: 'Torres',
        email: 'elena@example.test',
        role: 'admin',
        companyName: 'Finca anterior',
      );

  @override
  Future<UserProfile> updateCurrentAdminData({
    required String firstName,
    required String lastName,
    required String? avatarUrl,
  }) async {
    adminWrites++;
    return (await getCurrentProfile()).copyWith(
      firstName: firstName.trim(),
      lastName: lastName.trim(),
      avatarUrl: avatarUrl,
    );
  }

  @override
  Future<UserProfile> updateCurrentData({
    required String firstName,
    required String lastName,
    required String companyName,
  }) async {
    commercialWrites++;
    throw StateError('El perfil administrativo requiere su propio guardado.');
  }
}

void main() {
  testWidgets(
    'Mis datos permite editar el nombre de una cuenta administrativa',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final service = _SessionService();
      final profiles = _AdminProfiles(service);
      final auth = AuthViewModel(
        supabaseService: service,
        profileRepository: profiles,
        adminProfileEditingEnabled: true,
      );
      addTearDown(auth.dispose);
      await auth.initialLoad;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: auth,
          child: MaterialApp(home: ProfileDataView(supabaseService: service)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rol asignado'), findsOneWidget);
      expect(find.text('Administrador'), findsOneWidget);
      expect(find.text('elena@example.test'), findsOneWidget);
      expect(find.text('Celular y contacto'), findsNothing);
      expect(find.textContaining('WhatsApp'), findsNothing);
      expect(find.textContaining('conversaciones'), findsNothing);
      expect(find.textContaining('Finca'), findsNothing);

      final editableFields = tester.widgetList<EditableText>(
        find.byType(EditableText),
      );
      expect(editableFields.where((field) => field.readOnly), hasLength(2));
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Cambiar foto'),
            )
            .onPressed,
        isNotNull,
      );

      await tester.enterText(find.byType(TextFormField).first, ' Elena María ');
      await tester.tap(find.text('Guardar perfil'));
      await tester.pumpAndSettle();

      expect(profiles.adminWrites, 1);
      expect(profiles.commercialWrites, 0);
      expect(auth.displayName, 'Elena María Torres');
      expect(auth.profile?.role, 'admin');
      expect(auth.profile?.email, 'elena@example.test');
      expect(auth.profile?.companyName, 'Finca anterior');
    },
  );
}
