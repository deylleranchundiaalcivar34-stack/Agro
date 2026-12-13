import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../../../core/behavior/device_features.dart';

enum JourneyGpsAccess {
  allowed,
  disabledInApp,
  denied,
  deniedForever,
  serviceOff,
}

/// Sin permisos de segundo plano; el consentimiento local siempre prevalece.
class JourneyLocationSource {
  JourneyLocationSource({DeviceFeatures? features})
    : _features = features ?? DeviceFeatures.instance;
  final DeviceFeatures _features;
  Future<JourneyGpsAccess> access({bool request = false}) async {
    if (!_features.isEnabled(DeviceFeature.location)) {
      return JourneyGpsAccess.disabledInApp;
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      return JourneyGpsAccess.serviceOff;
    }
    var permission = await Geolocator.checkPermission();
    if (!_features.isEnabled(DeviceFeature.location)) {
      return JourneyGpsAccess.disabledInApp;
    }
    if (request && permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (!_features.isEnabled(DeviceFeature.location)) {
      return JourneyGpsAccess.disabledInApp;
    }
    return switch (permission) {
      LocationPermission.whileInUse ||
      LocationPermission.always => JourneyGpsAccess.allowed,
      LocationPermission.deniedForever => JourneyGpsAccess.deniedForever,
      _ => JourneyGpsAccess.denied,
    };
  }

  Stream<Position> positions() => Geolocator.getPositionStream(
    locationSettings: defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 0,
            intervalDuration: const Duration(seconds: 3),
          )
        : const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 0,
          ),
  );
  Stream<bool> services() => Geolocator.getServiceStatusStream().map(
    (s) => s == ServiceStatus.enabled,
  );
}
