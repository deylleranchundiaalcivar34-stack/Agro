import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:provider/provider.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/analytics/usage_analytics.dart';
import 'core/network/supabase_service.dart';
import 'core/behavior/device_features.dart';
import 'core/constants/app_colors.dart';
import 'core/widgets/agro_ui.dart';
import 'features/auth/data/repositories/profile_repository.dart';
import 'features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'features/products/data/repositories/products_repository.dart';
import 'features/products/presentation/viewmodels/products_viewmodel.dart';
import 'features/splash/splash_view.dart';
import 'features/profile/data/services/local_biometric_lock.dart';
import 'features/profile/data/repositories/profile_notifications_repository.dart';
import 'features/profile/presentation/viewmodels/profile_notifications_viewmodel.dart';
import 'features/favorites/data/repositories/favorites_repository.dart';
import 'features/favorites/presentation/viewmodels/favorites_viewmodel.dart';
import 'core/notifications/push_notifications_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(agroFcmBackgroundHandler);
    } catch (error) {
      debugPrint('Agro+ inicia sin Firebase Push: $error');
    }
  }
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
  Object? _startupError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
  }

  Future<void> _initialize() async {
    final startupWatch = Stopwatch()..start();
    try {
      await Future.wait([
        dotenv.load(fileName: '.env'),
        DeviceFeatures.instance.load(),
      ]);
      await Supabase.initialize(
        url: dotenv.env['SUPABASE_URL']!,
        // ignore: deprecated_member_use
        anonKey: dotenv.env['SUPABASE_ANON_KEY']!,
      );
      final service = SupabaseService();
      final auth = AuthViewModel(
        supabaseService: service,
        profileRepository: ProfileRepository(supabaseService: service),
      );
      await auth.initialLoad;
      if (kProfileMode) {
        debugPrint(
          'Agro+ servicios y perfil: ${startupWatch.elapsedMilliseconds} ms',
        );
      }
      if (!mounted) {
        auth.dispose();
        return;
      }
      setState(() => _authViewModel = auth);
    } catch (error) {
      if (mounted) setState(() => _startupError = error);
    }
  }

  @override
  void dispose() {
    _authViewModel?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_startupError != null) {
      return MaterialApp(
        home: Scaffold(
          backgroundColor: AppColors.background,
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('No se pudo iniciar Agro+.'),
                TextButton(
                  onPressed: () {
                    setState(() => _startupError = null);
                    _initialize();
                  },
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final auth = _authViewModel;
    return ColoredBox(
      color: AppColors.background,
      child: auth == null
          ? MaterialApp(
              key: const ValueKey('brand'),
              debugShowCheckedModeBanner: false,

              home: const SplashView(autoNavigate: false),
            )
          : MultiProvider(
              key: const ValueKey('app'),
              providers: [
                ChangeNotifierProvider<AuthViewModel>.value(value: auth),
                ChangeNotifierProvider(
                  create: (_) => UsageAnalytics.firebase()..restore(),
                ),
                ChangeNotifierProvider(create: (_) => LocalBiometricLock()),
                ChangeNotifierProxyProvider<
                  AuthViewModel,
                  ProfileNotificationsViewModel
                >(
                  create: (_) => ProfileNotificationsViewModel(
                    ProfileNotificationsRepository(
                      supabaseService: SupabaseService(),
                    ),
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
                ChangeNotifierProvider(
                  create: (_) => ProductsViewModel(
                    productsRepository: ProductsRepository(
                      supabaseService: SupabaseService(),
                    ),
                  ),
                ),
              ],
              child: const AgroApp(),
            ),
    );
  }
}
