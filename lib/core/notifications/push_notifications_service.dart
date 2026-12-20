import 'native_foreground_notifications.dart';

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../behavior/device_features.dart';
import '../behavior/device_permissions.dart';
import '../network/supabase_service.dart';

typedef PushNotificationTap = void Function(Map<String, dynamic> data);
typedef PushForegroundNotification = void Function(RemoteMessage message);

class PushNotificationsService {
  PushNotificationsService._();

  static final PushNotificationsService instance = PushNotificationsService._();

  static bool hasSystemAuthorization(
    AuthorizationStatus status,
    DevicePermissionState? native,
  ) =>
      (status == AuthorizationStatus.authorized ||
          status == AuthorizationStatus.provisional) &&
      (native == null ||
          native == DevicePermissionState.unavailable ||
          native == DevicePermissionState.granted);

  SupabaseService? _supabase;
  PushNotificationTap? _onTap;
  PushForegroundNotification? _onForegroundNotification;
  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<String>? _unregisteredSubscription;
  Future<void> _deviceOperation = Future.value();
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  String? _registeredInstallationId;
  bool _initialized = false;
  bool _systemAllowed = false;
  AppLifecycleListener? _lifecycle;
  final _seenForegroundEvents = <String>{};

  bool get _supportsFcm =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _enabled =>
      DeviceFeatures.instance.isEnabled(DeviceFeature.notifications);

  Future<void> _serialize(Future<void> Function() operation) =>
      _deviceOperation = _deviceOperation.then((_) => operation()).catchError((
        Object error,
      ) {
        debugPrint('Agro+ no pudo actualizar las notificaciones push: $error');
      });

  Future<void> initialize({
    required PushNotificationTap onTap,
    required PushForegroundNotification onForegroundNotification,
  }) async {
    if (!_supportsFcm || _initialized || Firebase.apps.isEmpty) return;
    _initialized = true;
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(registerIfAllowed()),
    );
    _supabase = SupabaseService();
    _onTap = onTap;
    await NativeForegroundNotifications.initialize(onTap);
    _onForegroundNotification = onForegroundNotification;

    _foregroundSubscription = FirebaseMessaging.onMessage.listen((message) {
      if (_enabled && _systemAllowed) {
        final eventId = message.data['event_id'] ?? message.messageId;
        if (eventId is String && eventId.isNotEmpty) {
          if (!_seenForegroundEvents.add(eventId)) return;
          if (_seenForegroundEvents.length > 100) {
            _seenForegroundEvents.remove(_seenForegroundEvents.first);
          }
        }
        _onForegroundNotification?.call(message);
      }
    });
    final messaging = FirebaseMessaging.instance;
    _tokenSubscription = messaging.onRegistered.listen((installationId) {
      _registeredInstallationId = installationId;
      final user = _supabase?.currentUser;
      if (user == null) return;
      unawaited(
        _serialize(() async {
          if (_enabled &&
              _systemAllowed &&
              _supabase?.currentUser?.id == user.id) {
            await _saveToken(installationId, user.id);
          }
        }),
      );
    });
    _unregisteredSubscription = messaging.onUnregistered.listen((
      installationId,
    ) {
      final user = _supabase?.currentUser;
      if (user == null) return;
      unawaited(
        _serialize(() async {
          if ((!_enabled || !_systemAllowed) &&
              _supabase?.currentUser?.id == user.id) {
            await _deleteToken(installationId, user.id);
          }
        }),
      );
    });
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      (message) => _onTap?.call(message.data),
    );
    _authSubscription = _supabase!.authStateChanges.listen((state) {
      if (state.event == AuthChangeEvent.signedOut) {
        _seenForegroundEvents.clear();
      }
      if (state.session != null) unawaited(registerIfAllowed());
    });

    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) _onTap?.call(initialMessage.data);
    if (_supabase!.currentUser != null) await registerIfAllowed();
  }

  Future<void> registerIfAllowed() => _serialize(() async {
    final user = _supabase?.currentUser;
    if (!_supportsFcm || !_initialized || user == null) return;

    final messaging = FirebaseMessaging.instance;
    if (!_enabled) {
      _systemAllowed = false;
      await messaging.setAutoInitEnabled(false);
      await _removeRegistration(user.id);
      return;
    }
    final settings = await messaging.getNotificationSettings();
    final status = settings.authorizationStatus;
    final native = (await DevicePermissions.readAndroid())['notifications'];
    _systemAllowed = hasSystemAuthorization(status, native);
    if (!_systemAllowed) {
      await messaging.setAutoInitEnabled(false);
      await _removeRegistration(user.id);
      return;
    }
    if (_enabled &&
        (status == AuthorizationStatus.authorized ||
            status == AuthorizationStatus.provisional)) {
      if (!messaging.isAutoInitEnabled) {
        await messaging.setAutoInitEnabled(true);
      }
      await messaging.register();
    }
  });

  Future<void> _saveToken(String token, String userId) async {
    await _supabase!.client.from('dispositivos_fcm').upsert({
      'id_usuario': userId,
      'token': token,
      'plataforma': 'android',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'id_usuario,token');
  }

  Future<void> _deleteToken(String installationId, String userId) async {
    await _supabase!.client
        .from('dispositivos_fcm')
        .delete()
        .eq('id_usuario', userId)
        .eq('token', installationId);
  }

  Future<void> _removeRegistration(String userId) async {
    final installationId = _registeredInstallationId;
    await Future.wait([
      FirebaseMessaging.instance.unregister(),
      if (installationId != null) _deleteToken(installationId, userId),
    ]);
    _registeredInstallationId = null;
  }

  Future<void> unregisterCurrentDevice() => _serialize(() async {
    final user = _supabase?.currentUser;
    if (!_supportsFcm || user == null || Firebase.apps.isEmpty) return;
    if (_registeredInstallationId != null) await _removeRegistration(user.id);
  });

  Future<void> dispose() async {
    _lifecycle?.dispose();
    _lifecycle = null;
    await _authSubscription?.cancel();
    await _tokenSubscription?.cancel();
    await _unregisteredSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    _seenForegroundEvents.clear();
    _initialized = false;
    _systemAllowed = false;
  }
}

@pragma('vm:entry-point')
Future<void> agroFcmBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) await Firebase.initializeApp();
}
