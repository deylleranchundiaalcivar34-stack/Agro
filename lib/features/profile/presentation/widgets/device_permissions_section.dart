import '../../../../core/widgets/agro_feedback.dart';
import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../../../core/behavior/device_features.dart';
import '../../../../core/behavior/device_permissions.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/notifications/push_notifications_service.dart';

class DevicePermissionsSection extends StatefulWidget {
  const DevicePermissionsSection({super.key, this.isAdministrator = false});

  final bool isAdministrator;

  @override
  State<DevicePermissionsSection> createState() =>
      _DevicePermissionsSectionState();
}

class _DevicePermissionsSectionState extends State<DevicePermissionsSection> {
  final _features = DeviceFeatures.instance;
  late final AppLifecycleListener _lifecycle;
  bool? _locationAllowed;
  bool? _notificationsAllowed;
  Map<String, DevicePermissionState> _states = {};
  bool? _gps;
  bool _busy = false;
  int _readVersion = 0;

  bool get _mobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  bool get _pushAvailable =>
      _mobile &&
      defaultTargetPlatform == TargetPlatform.android &&
      Firebase.apps.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(_readPermissions());
        if (_pushAvailable) {
          unawaited(PushNotificationsService.instance.registerIfAllowed());
        }
      },
    );
    unawaited(_readPermissions());
  }

  @override
  void didUpdateWidget(covariant DevicePermissionsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isAdministrator != widget.isAdministrator) {
      unawaited(_readPermissions());
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _readPermissions() async {
    if (!_mobile) return;
    final version = ++_readVersion;
    final states = await DevicePermissions.readAndroid();
    final (location, notifications) = await (
      _readLocation(),
      _readNotifications(),
    ).wait;
    bool? gps;
    try {
      gps = await Geolocator.isLocationServiceEnabled();
    } catch (_) {}
    if (!mounted || version != _readVersion) return;
    setState(() {
      _states = {
        ...states,
        'microphone': states['microphone'] ?? DevicePermissionState.unavailable,
      };
      _gps = gps;
      _locationAllowed = location;
      final nativeNotifications = states['notifications'];
      _notificationsAllowed =
          nativeNotifications == null ||
              nativeNotifications == DevicePermissionState.unavailable
          ? notifications
          : nativeNotifications == DevicePermissionState.granted;
    });
  }

  Future<bool?> _readLocation() async {
    try {
      final permission = await Geolocator.checkPermission();
      return permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;
    } catch (_) {
      return null;
    }
  }

  Future<bool?> _readNotifications() async {
    if (!_pushAvailable) return null;
    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings();
      return settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return null;
    }
  }

  Future<void> _setFeature(DeviceFeature feature, bool enabled) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (feature != DeviceFeature.microphone) {
        await _features.setEnabled(feature, enabled);
      }
      if (enabled && feature != DeviceFeature.photos) {
        await _authorize(feature);
      }
      if (feature == DeviceFeature.notifications) {
        unawaited(PushNotificationsService.instance.registerIfAllowed());
      }
    } catch (_) {
      _showMessage('No se pudo guardar el cambio.');
    } finally {
      await _readPermissions();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _authorize(DeviceFeature feature) async {
    if (feature == DeviceFeature.microphone) {
      var state =
          (await DevicePermissions.readAndroid())['microphone'] ??
          DevicePermissionState.unavailable;
      if (!mounted) return;
      if (state == DevicePermissionState.pending ||
          state == DevicePermissionState.denied) {
        state = await DevicePermissions.requestMicrophone();
      }
      if (!mounted) return;
      if (state == DevicePermissionState.permanentlyDenied ||
          state == DevicePermissionState.restricted) {
        final open = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Permiso del micrófono'),
            content: const Text(
              'Android ha bloqueado la solicitud del micrófono. Revisa el permiso de AGRO+ en Ajustes. Autorizarlo no activa la escucha.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Abrir ajustes'),
              ),
            ],
          ),
        );
        if (open == true && mounted) await _openSettings();
      } else if (state == DevicePermissionState.unavailable) {
        _showMessage('No se pudo comprobar el permiso del micrófono.');
      }
      return;
    }
    final state = _states[feature.name];
    if (state == DevicePermissionState.restricted ||
        state == DevicePermissionState.permanentlyDenied) {
      await _openSettings();
    } else if (feature == DeviceFeature.location) {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.deniedForever) {
        await _openSettings();
      } else if (permission == LocationPermission.denied) {
        await Geolocator.requestPermission();
      }
    } else if (_pushAvailable && _notificationsAllowed != true) {
      if (state == DevicePermissionState.denied ||
          _notificationsAllowed == false &&
              state != DevicePermissionState.pending) {
        await _openSettings();
      } else {
        await FirebaseMessaging.instance.requestPermission();
      }
      await PushNotificationsService.instance.registerIfAllowed();
    }
  }

  Future<void> _systemAction(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      _showMessage('No se pudo abrir el permiso. Intenta nuevamente.');
    } finally {
      await _readPermissions();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSettings() async {
    try {
      if (await Geolocator.openAppSettings()) return;
    } catch (_) {
      // The user can also reach the app's permissions from the phone settings.
    }
    _showMessage('Abre los ajustes de Agro+ en el teléfono.');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showAgroSnackBar(SnackBar(content: Text(message)));
  }

  Widget _permissionTile(
    DeviceFeature feature, {
    required IconData icon,
    required String title,
    required String description,
    bool? systemAllowed,
  }) => ListenableBuilder(
    listenable: _features,
    builder: (context, child) {
      final enabled =
          feature == DeviceFeature.microphone || _features.isEnabled(feature);
      final picker = feature == DeviceFeature.photos;
      final active = enabled && (picker || systemAllowed == true);
      final state = _states[feature.name];
      final status = !enabled
          ? 'Pausado en AGRO+'
          : picker
          ? 'Habilitado · selector del sistema'
          : systemAllowed == true
          ? 'Permitido'
          : state?.label ??
                (systemAllowed == false ? 'Denegado' : 'Comprobando permiso…');
      final text = Theme.of(context).textTheme;
      return SwitchListTile.adaptive(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
        secondary: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.primarySurface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 22, color: AppColors.primary),
        ),
        title: Text(
          title,
          style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                description,
                style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 3),
              Text(
                status,
                style: text.bodySmall?.copyWith(
                  color: active ? AppColors.primary : AppColors.textSecondary,
                ),
              ),
              if (feature == DeviceFeature.location && _gps == false)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _systemAction(() async {
                          if (!await DevicePermissions.openSettings(
                            gps: true,
                          )) {
                            _showMessage(
                              'Activa el GPS en los ajustes del teléfono.',
                            );
                          }
                        }),
                  child: const Text('GPS apagado · Configurar'),
                ),
            ],
          ),
        ),
        value: active,
        onChanged: _busy
            ? null
            : (value) {
                // Android revokes runtime permissions in Settings, never optimistically.
                if (!picker && !value) {
                  unawaited(_systemAction(_openSettings));
                } else {
                  unawaited(_setFeature(feature, value));
                }
              },
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    if (!_mobile) return const SizedBox.shrink();
    const divider = Divider(height: 1, indent: 16, endIndent: 16);
    return Card(
      margin: EdgeInsets.zero,
      color: AppColors.surface,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: AppColors.divider),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
            child: Text(
              'Permisos de la aplicación',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          _permissionTile(
            DeviceFeature.location,
            icon: Icons.location_on_outlined,
            title: 'Ubicación',
            description: 'Mapas y recorridos',
            systemAllowed: _locationAllowed,
          ),
          divider,
          _permissionTile(
            DeviceFeature.photos,
            icon: Icons.photo_camera_outlined,
            title: 'Cámara y galería',
            description: widget.isAdministrator
                ? 'Foto del perfil'
                : 'Fotografías de productos y perfil',
          ),
          if (defaultTargetPlatform == TargetPlatform.android) ...[
            divider,
            _permissionTile(
              DeviceFeature.microphone,
              icon: Icons.mic_none_rounded,
              title: 'Micrófono',
              description: 'Dictado y asistente por voz',
              systemAllowed: _states['microphone'] == null
                  ? null
                  : _states['microphone'] == DevicePermissionState.granted,
            ),
          ],
          if (_pushAvailable) ...[
            divider,
            _permissionTile(
              DeviceFeature.notifications,
              icon: Icons.notifications_outlined,
              title: 'Notificaciones',
              description: 'Mensajes, pedidos y visitas',
              systemAllowed: _notificationsAllowed,
            ),
          ],
          divider,
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 4,
            ),
            leading: const Icon(
              Icons.settings_outlined,
              size: 20,
              color: AppColors.textSecondary,
            ),
            title: const Text('Administrar permisos del dispositivo'),
            trailing: const Icon(
              Icons.open_in_new,
              size: 18,
              color: AppColors.textSecondary,
            ),
            onTap: _busy ? null : () => _systemAction(_openSettings),
          ),
        ],
      ),
    );
  }
}
