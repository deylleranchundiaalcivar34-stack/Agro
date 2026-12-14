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
      _states = states;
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
      await _features.setEnabled(feature, enabled);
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

  Widget _systemTile(
    DeviceFeature feature,
    String title,
    IconData icon,
    bool? allowed,
  ) {
    final state = _states[feature.name];
    final granted = allowed == true;
    final label = granted
        ? DevicePermissionState.granted.label
        : state?.label ??
              (allowed == false
                  ? DevicePermissionState.denied.label
                  : DevicePermissionState.unavailable.label);
    return ListTile(
      leading: Icon(icon, color: AppColors.primary),
      title: Text(title),
      subtitle: Text(label),
      trailing: TextButton(
        onPressed: _busy
            ? null
            : () => _systemAction(() async {
                if (granted || state == DevicePermissionState.unavailable) {
                  await _openSettings();
                } else {
                  await _authorize(feature);
                }
              }),
        child: Text(
          granted ||
                  state == DevicePermissionState.restricted ||
                  state == DevicePermissionState.permanentlyDenied
              ? 'Ajustes'
              : 'Permitir',
        ),
      ),
    );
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
        subtitle: Text(description),
        value: enabled,
        onChanged: _busy ? null : (value) => _setFeature(feature, value),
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
          'Permisos del sistema',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        const Text(
          'Estado real del teléfono. Compartir tu ubicación requiere una autorización independiente.',
        ),
        const SizedBox(height: 12),
        _systemTile(
          DeviceFeature.location,
          'Acceso a ubicación',
          Icons.location_on_outlined,
          _locationAllowed,
        ),
        ListTile(
          leading: const Icon(Icons.gps_fixed, color: AppColors.primary),
          title: const Text('GPS del teléfono'),
          subtitle: Text(
            _gps == null
                ? 'No se pudo comprobar'
                : _gps!
                ? 'Encendido'
                : 'Apagado · independiente del permiso',
          ),
          trailing: TextButton(
            onPressed: _busy
                ? null
                : () => _systemAction(() async {
                    if (!await DevicePermissions.openSettings(gps: true)) {
                      _showMessage(
                        'Activa la ubicación en los ajustes del teléfono.',
                      );
                    }
                  }),
            child: const Text('Configurar'),
          ),
        ),
        if (_pushAvailable)
          _systemTile(
            DeviceFeature.notifications,
            'Avisos del sistema',
            Icons.notifications_outlined,
            _notificationsAllowed,
          ),
        const ListTile(
          leading: Icon(Icons.photo_library_outlined, color: AppColors.primary),
          title: Text('Acceso a cámara y fotografías'),
          subtitle: Text(
            'Se autoriza al tomar o elegir una foto con el selector del sistema. No se solicita acceso a toda tu galería.',
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Preferencias de AGRO+',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        const Text(
          'Permite o pausa funciones en la app. Apagarlas no revoca los permisos del sistema.',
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
              ...[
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
            onPressed: _busy ? null : () => _systemAction(_openSettings),
            icon: const Icon(Icons.settings_outlined),
            label: const Text('Abrir ajustes del teléfono'),
          ),
        ),
      ],
    );
  }
}
