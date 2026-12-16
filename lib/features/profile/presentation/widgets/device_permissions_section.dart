import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../../../core/behavior/device_features.dart';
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
    final (location, notifications) = await (
      widget.isAdministrator ? Future<bool?>.value() : _readLocation(),
      _readNotifications(),
    ).wait;
    if (!mounted) return;
    setState(() {
      _locationAllowed = location;
      _notificationsAllowed = notifications;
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
    try {
      await _features.setEnabled(feature, enabled);
      if (feature == DeviceFeature.notifications) {
        unawaited(PushNotificationsService.instance.registerIfAllowed());
      }
    } catch (_) {
      _showMessage('No se pudo guardar el cambio.');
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
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _featureTile(
    DeviceFeature feature, {
    required IconData icon,
    required String title,
    required String description,
    bool? systemAllowed,
  }) => ListenableBuilder(
    listenable: _features,
    builder: (context, child) {
      final enabled = _features.isEnabled(feature);
      return SwitchListTile.adaptive(
        secondary: Icon(icon, color: AppColors.primary),
        title: Text(title),
        subtitle: Text(
          enabled && systemAllowed == false
              ? '$description Falta permitir el acceso en Ajustes.'
              : description,
        ),
        value: enabled,
        onChanged: (value) => _setFeature(feature, value),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    if (!_mobile) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Permisos del dispositivo',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        const Text(
          'Elige qué usa Agro+. Los permisos del sistema se gestionan '
          'en los ajustes del teléfono.',
        ),
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          color: AppColors.surface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: const BorderSide(color: AppColors.divider),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            children: [
              if (!widget.isAdministrator) ...[
                _featureTile(
                  DeviceFeature.location,
                  icon: Icons.location_on_outlined,
                  title: 'Ubicación',
                  description: 'Encuentra productores cerca de ti en Mapa.',
                  systemAllowed: _locationAllowed,
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
              ],
              if (_pushAvailable) ...[
                _featureTile(
                  DeviceFeature.notifications,
                  icon: Icons.notifications_outlined,
                  title: 'Notificaciones',
                  description: widget.isAdministrator
                      ? 'Permite recibir avisos de Administración cuando estén disponibles.'
                      : 'Recibe avisos de nuevos mensajes.',
                  systemAllowed: _notificationsAllowed,
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
              ],
              _featureTile(
                DeviceFeature.photos,
                icon: Icons.photo_camera_outlined,
                title: 'Cámara y galería',
                description: widget.isAdministrator
                    ? 'Elige una foto para tu perfil administrativo.'
                    : 'Toma fotos y elige imágenes en Agro+.',
              ),
            ],
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
            label: const Text('Abrir ajustes del teléfono'),
          ),
        ),
      ],
    );
  }
}
