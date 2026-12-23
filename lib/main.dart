import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:provider/provider.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/analytics/usage_analytics.dart';
import 'core/network/supabase_service.dart';
import 'core/behavior/device_features.dart';
import 'core/constants/app_colors.dart';
import 'core/constants/public_configuration.dart';
import 'core/services/agro_vision_service.dart';
import 'core/widgets/agro_ui.dart';
import 'features/auth/data/repositories/profile_repository.dart';
import 'features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'features/products/data/repositories/products_repository.dart';
import 'features/products/data/models/phase_proposal.dart';
import 'features/products/data/services/phase_service.dart';
import 'features/products/data/repositories/phase_repository.dart';
import 'features/products/presentation/viewmodels/phase_viewmodel.dart';
import 'features/products/presentation/viewmodels/products_viewmodel.dart';
import 'features/splash/startup_loading_view.dart';
import 'features/splash/startup_viewmodel.dart';
import 'features/home/presentation/viewmodels/home_viewmodel.dart';
import 'core/theme/app_theme.dart';
import 'features/profile/data/services/local_biometric_lock.dart';
import 'features/profile/data/repositories/profile_notifications_repository.dart';
import 'features/profile/presentation/viewmodels/profile_notifications_viewmodel.dart';
import 'features/favorites/data/repositories/favorites_repository.dart';
import 'features/favorites/presentation/viewmodels/favorites_viewmodel.dart';
import 'core/notifications/push_notifications_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(AgroUi.lightSystemBars);

  runApp(const _AgroBootstrap());
}

class _AgroBootstrap extends StatefulWidget {
  const _AgroBootstrap();

  @override
  State<_AgroBootstrap> createState() => _AgroBootstrapState();
}

class _AgroBootstrapState extends State<_AgroBootstrap> {
  AuthViewModel? _authViewModel;
  late final StartupViewModel _startup;
  ProductsViewModel? _products;
  HomeViewModel? _home;
  Future<void>? _services;
  bool _hasStoredSession = false;
  Future<void> _initializeServices() =>
      _services ??= _loadServices().catchError((Object error) {
        _services = null;
        throw error;
      });
  Future<void> _loadServices() async {
    // El APK solo recibe la configuración pública del cliente de Supabase.
    final url = PublicConfiguration.supabaseUrl.trim();
    final anonKey = PublicConfiguration.supabaseAnonKey.trim();
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        anonKey.isEmpty) {
      throw const MissingStartupConfiguration();
    }

    final firebase = () async {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          await Firebase.initializeApp();
          FirebaseMessaging.onBackgroundMessage(agroFcmBackgroundHandler);
        } catch (error) {
          debugPrint('Agro+ inicia sin Firebase Push: $error');
        }
      }
    }();
    await DeviceFeatures.instance.load();
    await Supabase.initialize(
      url: url,
      // ignore: deprecated_member_use
      anonKey: anonKey,
    );
    if (mounted) {
      setState(
        () => _hasStoredSession =
            Supabase.instance.client.auth.currentSession != null,
      );
    }
    await firebase;
  }

  Future<void> _restoreSession() async {
    final service = SupabaseService();
    final auth = _authViewModel ??= AuthViewModel(
      supabaseService: service,
      profileRepository: ProfileRepository(supabaseService: service),
    );
    await auth.restoreSession();
    if (auth.status == AuthStatus.error) {
      throw StateError('Perfil no disponible');
    }
  }

  Future<void> _prepareHome() async {
    if (!mounted) return;
    final auth = _authViewModel!;
    _products ??= ProductsViewModel(
      productsRepository: ProductsRepository(
        supabaseService: SupabaseService(),
      ),
    );
    if (!auth.isAuthenticated || auth.isVerifiedAdministrator) return;
    _home ??= HomeViewModel(supabaseService: SupabaseService());
    await _products!.loadCatalogue(timeout: const Duration(seconds: 8));
  }

  @override
  void initState() {
    super.initState();
    _startup = StartupViewModel(
      initialize: _initializeServices,
      restoreSession: _restoreSession,
      prepareHome: _prepareHome,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_startup.start());
    });
  }

  @override
  void dispose() {
    _startup.dispose();
    _products?.dispose();
    _home?.dispose();
    _authViewModel?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _startup,
      builder: (context, _) {
        if (_startup.status != StartupStatus.ready) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            home: StartupLoadingView(
              sessionAvailable: _hasStoredSession,
              errorMessage: _startup.errorMessage,
              onRetry: () => _startup.start(),
            ),
          );
        }
        final auth = _authViewModel!;
        return ColoredBox(
          color: AppColors.background,
          child: MultiProvider(
            key: const ValueKey('app'),
            providers: [
              ChangeNotifierProvider<AuthViewModel>.value(value: auth),
              ChangeNotifierProvider(
                create: (_) => UsageAnalytics.firebase()..restore(),
              ),
              ChangeNotifierProvider(create: (_) => LocalBiometricLock()),
              Provider<AgroVisionService>(
                create: (_) => AgroVisionService(),
                dispose: (_, service) => unawaited(service.dispose()),
              ),
              // No construir el servicio ni consultar RPC sin una compilación habilitada.
              if (assistedPhasesEnabled)
                ChangeNotifierProxyProvider<AuthViewModel, PhaseViewModel>(
                  create: (_) => PhaseViewModel(
                    PhaseRepository(PhaseService(SupabaseService())),
                  ),
                  update: (_, auth, phases) => phases!
                    ..setAccount(
                      auth.isAuthenticated &&
                              auth.selectedRole == UserRole.producer &&
                              !auth.isVerifiedAdministrator
                          ? auth.currentUser?.id
                          : null,
                    ),
                ),
              ChangeNotifierProxyProvider<
                AuthViewModel,
                ProfileNotificationsViewModel
              >(
                create: (context) => ProfileNotificationsViewModel(
                  ProfileNotificationsRepository(
                    supabaseService: SupabaseService(),
                  ),
                  phases: context.read<PhaseViewModel?>(),
                ),
                update: (_, auth, inbox) =>
                    inbox!..setAccount(auth.currentUser?.id),
              ),
              ChangeNotifierProvider(
                create: (_) => FavoritesViewModel(
                  repository: FavoritesRepository(
                    supabaseService: SupabaseService(),
                  ),
                ),
              ),
              ChangeNotifierProvider<ProductsViewModel>.value(
                value: _products!,
              ),
              if (_home != null)
                ChangeNotifierProvider<HomeViewModel>.value(value: _home!),
            ],
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: auth.isAuthenticated ? 0 : 1, end: 1),
              duration:
                  MediaQueryData.fromView(View.of(context)).disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              child: const AgroApp(),
              builder: (_, value, child) =>
                  Opacity(opacity: value, child: child),
            ),
          ),
        );
      },
    );
  }
}
