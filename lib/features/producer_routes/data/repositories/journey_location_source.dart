import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

enum JourneyGpsAccess { allowed, denied, deniedForever, serviceOff }

/// Solo se escucha mientras la pantalla de ejecución está en primer plano.
class JourneyLocationSource {
  Future<JourneyGpsAccess> access({bool request = false}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return JourneyGpsAccess.serviceOff;
    }
    var permission = await Geolocator.checkPermission();
    if (request && permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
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
