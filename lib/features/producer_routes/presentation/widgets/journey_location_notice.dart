import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../../../core/widgets/permission_notice.dart';
import '../../data/repositories/journey_location_source.dart';

/// Solo en acciones explícitas; reemplaza el aviso anterior en vez de apilarlo.
void showJourneyLocationNotice(BuildContext context, JourneyGpsAccess access) {
  if (access == JourneyGpsAccess.allowed) return;
  if (access == JourneyGpsAccess.deniedForever) {
    showPermissionNotice(
      context,
      'Permite Ubicación en los ajustes de Android.',
      actionLabel: 'Abrir ajustes',
      onAction: () {
        Geolocator.openAppSettings();
      },
    );
  } else if (access == JourneyGpsAccess.serviceOff) {
    showPermissionNotice(
      context,
      'Activa el GPS del teléfono.',
      actionLabel: 'Activar GPS',
      onAction: () {
        Geolocator.openLocationSettings();
      },
    );
  } else {
    showPermissionNotice(
      context,
      access == JourneyGpsAccess.disabledInApp
          ? 'Activa Ubicación en Seguridad para usar esta función.'
          : 'Permite el acceso a Ubicación para usar esta función.',
    );
  }
}
