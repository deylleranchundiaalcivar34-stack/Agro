import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

enum DevicePermissionState {
  granted,
  denied,
  pending,
  restricted,
  permanentlyDenied,
  notRequired,
  unavailable,
}

extension DevicePermissionLabel on DevicePermissionState {
  String get label => switch (this) {
    DevicePermissionState.granted => 'Permitido',
    DevicePermissionState.denied => 'Denegado',
    DevicePermissionState.pending => 'Pendiente de autorización',
    DevicePermissionState.restricted => 'Restringido por el dispositivo',
    DevicePermissionState.permanentlyDenied => 'Denegado · requiere ajustes',
    DevicePermissionState.notRequired => 'Selector del sistema',
    DevicePermissionState.unavailable => 'No se pudo comprobar',
  };
}

/// Estados del sistema, independientes de las preferencias de DeviceFeatures.
class DevicePermissions {
  /// Never prompts during passive reads; callers opt in after a user action.
  static Future<LocationPermission> location({bool request = false}) async {
    var permission = await Geolocator.checkPermission();
    if (request && permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission;
  }

  static const channel = MethodChannel('agro/device_permissions');
  static DevicePermissionState parse(Object? value) =>
      DevicePermissionState.values.firstWhere(
        (s) => s.name == value,
        orElse: () => DevicePermissionState.unavailable,
      );
  static Future<Map<String, DevicePermissionState>> readAndroid() async {
    try {
      final values = await channel.invokeMapMethod<String, String>('read');
      return {for (final e in (values ?? {}).entries) e.key: parse(e.value)};
    } on MissingPluginException {
      return {};
    } on PlatformException {
      return {};
    }
  }

  static Future<bool> openSettings({bool gps = false}) =>
      gps ? Geolocator.openLocationSettings() : Geolocator.openAppSettings();

  static Future<DevicePermissionState> requestMicrophone() async {
    try {
      return parse(await channel.invokeMethod<String>('requestMicrophone'));
    } on MissingPluginException {
      return DevicePermissionState.unavailable;
    } on PlatformException {
      return DevicePermissionState.unavailable;
    }
  }
}
