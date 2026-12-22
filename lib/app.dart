import 'features/profile/data/repositories/notification_destination.dart';
import 'features/profile/data/models/profile_notification.dart';
import 'core/widgets/agro_feedback.dart';
import 'features/profile/presentation/viewmodels/profile_notifications_viewmodel.dart';
import 'core/notifications/native_foreground_notifications.dart';

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'core/router/app_router.dart';
import 'core/router/navigation.dart';
import 'core/analytics/usage_analytics.dart';
import 'core/constants/app_routes.dart';
import 'core/behavior/agro_scroll_behavior.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'features/profile/presentation/widgets/biometric_lock_gate.dart';
import 'core/notifications/push_notifications_service.dart';
import 'core/network/supabase_service.dart';
import 'features/producer_routes/presentation/viewmodels/journey_foreground_session.dart';
import 'features/products/presentation/viewmodels/phase_viewmodel.dart';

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
  bool _openingPush = false;
  String? _noticeAccount;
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

  void _updateJourneyAccount() {
    final account = _auth.isAuthenticated ? _auth.currentUser?.id : null;
    if (account != _noticeAccount) {
      _noticeAccount = account;
      _scaffoldMessengerKey.currentState
        ?..clearSnackBars()
        ..removeCurrentSnackBar();
    }
    _journeys.setAccount(
      account != null && _auth.selectedRole == UserRole.producer
          ? account
          : null,
    );
  }

  void _handlePushTap(Map<String, dynamic> data) {
    if (!mounted || _openingPush) return;
    final owner = _auth.currentUser?.id;
    _openingPush = true;
    unawaited(
      _openChatNotice(data['kind']?.toString(), data)
          .catchError((Object _) {
            if (!mounted || owner == null || owner != _auth.currentUser?.id) return;
            _scaffoldMessengerKey.currentState?.showAgroSnackBar(
              AgroSnackBar(
                content: const Text(
                  'No se pudo abrir el aviso. Revisa tu bandeja.',
                ),
                kind: AgroFeedbackKind.warning,
              ),
            );
          })
          .whenComplete(() => _openingPush = false),
    );
  }

  Future<void> _openChatNotice(String? kind, Map<String, dynamic> data) async {
    final owner = SupabaseService().currentUser?.id;
    await _auth.initialLoad;
    await WidgetsBinding.instance.endOfFrame;
    bool current() =>
        mounted &&
        _auth.isAuthenticated &&
        owner != null &&
        _auth.currentUser?.id == owner;
    if (!current()) return;
    final recipient = data['recipient_id'];
    if (recipient != null && recipient != owner) return;
    // Los payloads anteriores sin destinatario solo abren la bandeja propia.
    if (recipient == null) {
      unawaited(
        _appRouter.router.pushOnce<void>(AppRoutes.profileNotifications),
      );
      return;
    }
    if (_auth.selectedRole == UserRole.admin) {
      unawaited(
        _appRouter.router.pushOnce<void>(AppRoutes.profileNotifications),
      );
      return;
    }
    if (kind == 'phase_proposal') {
      final ref = data['notification_id'] ?? data['proposal_id'];
      if (ref is! String) return;
      final phases = context.read<PhaseViewModel?>();
      if (phases == null || !phases.owns(owner!)) return;
      final target = await phases.open(ref);
      if (current() && target != null)
        unawaited(
          _appRouter.router.pushOnce<void>(target.location, extra: target),
        );
      return;
    }
    final (type, id) = switch (kind) {
      'visit_request' => ('visita_comercial', data['visit_request_id']),
      'message' => ('chat', data['chat_id']),
      'contact_request' ||
      'contact_response' => ('solicitud_contacto', data['request_id']),
      'purchase' => ('purchase', data['purchase_id']),
      'negotiation' => ('negotiation', data['negotiation_id']),
      _ => (null, null),
    };
    if (type == null || id is! String) {
      unawaited(
        _appRouter.router.pushOnce<void>(AppRoutes.profileNotifications),
      );
      return;
    }
    final item = ProfileNotification(
      id: 'push',
      title: '',
      message: '',
      isRead: false,
      referenceType: type,
      referenceId: id,
    );
    final location = await NotificationDestination(SupabaseService())
        .resolve(item, owner!);
    if (!current() || location == null) return;
    final inbox = context.read<ProfileNotificationsViewModel>();
    if (!inbox.owns(owner)) return;
    for (final notice
        in inbox.notifications
            .where(
              (n) =>
                  !n.isRead && n.referenceType == type && n.referenceId == id,
            )
            .toList()) {
      if (!current()) return;
      await inbox.markAsRead(notice.id);
    }
    if (current()) unawaited(_appRouter.router.pushOnce<void>(location));
  }

  void _showForegroundNotification(RemoteMessage message) {
    unawaited(
      NativeForegroundNotifications.show(message).catchError((Object error) {
        debugPrint('No se pudo mostrar el aviso nativo: $error');
      }),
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
