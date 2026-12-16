import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'core/router/app_router.dart';
import 'core/analytics/usage_analytics.dart';
import 'core/constants/app_routes.dart';
import 'core/behavior/agro_scroll_behavior.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'features/profile/presentation/widgets/biometric_lock_gate.dart';
import 'core/notifications/push_notifications_service.dart';
import 'core/network/supabase_service.dart';
import 'features/chat/data/models/unified_chat.dart';
import 'features/chat/data/repositories/contact_requests_repository.dart';
import 'features/chat/utils/chat_notification_route.dart';
import 'features/producer_routes/presentation/viewmodels/journey_foreground_session.dart';

class AgroApp extends StatefulWidget {
  const AgroApp({super.key});

  static const String entryLocation = AppRoutes.welcome;

  @override
  State<AgroApp> createState() => _AgroAppState();
}

class _AgroAppState extends State<AgroApp> {
  late final AppRouter _appRouter;
  late final AuthViewModel _auth;
  late final JourneyForegroundSession _journeys;
  UsageAnalytics? _usage;
  final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<Uri>? _linkSubscription;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthViewModel>();
    _journeys = JourneyForegroundSession();
    _auth.addListener(_updateJourneyAccount);
    _updateJourneyAccount();
    _appRouter = AppRouter(
      authViewModel: _auth,
      initialLocation: AgroApp.entryLocation,
    );
    unawaited(
      PushNotificationsService.instance
          .initialize(
            onTap: _handlePushTap,
            onForegroundNotification: _showForegroundNotification,
          )
          .catchError((Object error) {
            debugPrint('Agro+ no pudo iniciar las notificaciones: $error');
          }),
    );
    _linkSubscription = AppLinks().uriLinkStream.listen(_openEmailConfirmed);
    _usage = context.read<UsageAnalytics?>();
    if (_usage != null) {
      _auth.addListener(_updateUsageContext);
      _appRouter.router.routerDelegate.addListener(_updateUsageContext);
      _updateUsageContext();
    }
  }

  void _updateUsageContext() {
    final usage = _usage;
    if (usage == null) return;
    final role = _auth.selectedRole;
    usage.setMarketplaceSession(
      _auth.isAuthenticated &&
          (role == UserRole.buyer || role == UserRole.producer),
    );
    final configuration = _appRouter.router.routerDelegate.currentConfiguration;
    final active = configuration.lastOrNull;
    usage.observeRoute(
      active is ImperativeRouteMatch ? active.matches.uri : configuration.uri,
    );
  }

  void _updateJourneyAccount() => _journeys.setAccount(
    _auth.isAuthenticated && _auth.selectedRole == UserRole.producer
        ? _auth.currentUser?.id
        : null,
  );

  void _handlePushTap(Map<String, dynamic> data) {
    if (!mounted) return;
    final kind = data['kind']?.toString();
    final auth = context.read<AuthViewModel>();
    if (auth.selectedRole == UserRole.admin &&
        (kind == 'contact_request' ||
            kind == 'contact_response' ||
            kind == 'message' ||
            kind == 'negotiation' ||
            kind == 'purchase' ||
            kind == 'visit_request')) {
      _scaffoldMessengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Este aviso corresponde al chat comercial.'),
          ),
        );
      return;
    }
    unawaited(
      _openChatNotice(kind, data).catchError((Object error) {
        debugPrint('Agro+ no pudo abrir el aviso: $error');
      }),
    );
  }

  Future<void> _openChatNotice(String? kind, Map<String, dynamic> data) async {
    await _auth.initialLoad;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_auth.isAuthenticated) return;
    // Los avisos respetan la sesión hidratada y el modo seleccionado por la cuenta.
    if (_auth.isVerifiedAdministrator &&
        !_auth.isAdminProducerMode &&
        const {
          'contact_request',
          'contact_response',
          'message',
          'negotiation',
          'purchase',
        }.contains(kind)) {
      _scaffoldMessengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Abre el modo Productor desde el menú de cuenta para consultar el aviso.',
            ),
          ),
        );
      return;
    }
    final service = SupabaseService();
    final account = service.currentUser?.id;
    final location = await chatNotificationRoute(
      kind: kind,
      chatId: data['chat_id']?.toString(),
      requestId: data['request_id']?.toString(),
      purchaseId: data['purchase_id']?.toString(),
      negotiationId: data['negotiation_id']?.toString(),
      visitRequestId: data['visit_request_id']?.toString(),
      resolveRequest: unifiedChatEnabled
          ? ContactRequestsRepository(supabaseService: service)
                .conversationForRequest
          : null,
    );
    if (mounted && location != null && service.currentUser?.id == account) {
      _appRouter.router.go(location);
    }
  }

  void _showForegroundNotification(RemoteMessage message) {
    final title = message.notification?.title ?? 'Novedad en Agro+';
    final body = message.notification?.body ?? 'Tienes una nueva notificacion.';
    _scaffoldMessengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
          content: Row(
            children: [
              const Icon(Icons.notifications_active_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(body, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ],
          ),
          action: SnackBarAction(
            label: 'Ver',
            onPressed: () => _handlePushTap(message.data),
          ),
        ),
      );
  }

  Future<void> _openEmailConfirmed(Uri uri) async {
    if (uri.scheme != 'io.supabase.agro' || uri.host != 'auth') return;
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (mounted) _appRouter.router.go(AppRoutes.emailConfirmed);
  }

  @override
  void dispose() {
    _auth.removeListener(_updateJourneyAccount);
    _journeys.dispose();
    if (_usage != null) {
      _auth.removeListener(_updateUsageContext);
      _appRouter.router.routerDelegate.removeListener(_updateUsageContext);
    }
    _linkSubscription?.cancel();
    unawaited(PushNotificationsService.instance.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Provider<JourneyForegroundSession>.value(
      value: _journeys,
      child: MaterialApp.router(
        title: 'Agro+',
        scaffoldMessengerKey: _scaffoldMessengerKey,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        scrollBehavior: const AgroScrollBehavior(),
        routerConfig: _appRouter.router,
        builder: (context, child) =>
            BiometricLockGate(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}
