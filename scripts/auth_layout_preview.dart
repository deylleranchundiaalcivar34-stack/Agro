// Isolated visual harness: no Supabase session, account creation, or writes.
// flutter run --profile -t scripts/auth_layout_preview.dart -d emulator-5554
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/theme/app_theme.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/auth/presentation/views/login_view.dart';
import 'package:proyecto_agro/features/auth/presentation/views/register_view.dart';
import 'package:proyecto_agro/features/auth/presentation/views/forgot_password_view.dart';
import 'package:proyecto_agro/features/auth/presentation/views/reset_password_view.dart';

class _OfflineService extends SupabaseService {
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
  @override
  User? get currentUser => null;
  @override
  SupabaseClient get client =>
      throw StateError('Visual preview: network disabled');
}

void main() {
  final service = _OfflineService();
  final auth = AuthViewModel(
    supabaseService: service,
    profileRepository: ProfileRepository(supabaseService: service),
  );
  final router = GoRouter(
    initialLocation: AppRoutes.register,
    routes: [
      GoRoute(
        path: AppRoutes.register,
        builder: (_, _) => const RegisterView(),
      ),
      GoRoute(path: AppRoutes.login, builder: (_, _) => const LoginView()),
      GoRoute(
        path: AppRoutes.forgotPassword,
        builder: (_, _) => const ForgotPasswordView(),
      ),
      GoRoute(
        path: AppRoutes.resetPassword,
        builder: (_, _) => const ResetPasswordView(),
      ),
    ],
  );
  runApp(
    ChangeNotifierProvider.value(
      value: auth,
      child: MaterialApp.router(
        theme: AppTheme.lightTheme,
        routerConfig: router,
        debugShowCheckedModeBanner: false,
      ),
    ),
  );
}
