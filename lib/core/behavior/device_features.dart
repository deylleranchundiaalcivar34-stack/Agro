import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DeviceFeature { location, notifications, photos, microphone }

class DeviceFeatures extends ChangeNotifier {
  DeviceFeatures();

  static final instance = DeviceFeatures();
  final _enabled = <DeviceFeature, bool>{};

  bool isEnabled(DeviceFeature feature) => _enabled[feature] ?? true;

  String _key(DeviceFeature feature) {
    // Retain the saved camera preference when adding gallery access to it.
    final name = feature == DeviceFeature.photos ? 'camera' : feature.name;
    return 'agro_device_feature_$name';
  }

  Future<void> load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      for (final feature in DeviceFeature.values) {
        _enabled[feature] = preferences.getBool(_key(feature)) ?? true;
      }
      notifyListeners();
    } catch (error) {
      debugPrint('Agro+ no pudo leer las funciones del dispositivo: $error');
    }
  }

  Future<void> setEnabled(DeviceFeature feature, bool enabled) async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.setBool(_key(feature), enabled)) {
      throw StateError('No se pudo guardar la preferencia.');
    }
    _enabled[feature] = enabled;
    notifyListeners();
  }
}
