import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../data/repositories/journey_location_source.dart';

const journeyStartRadiusMeters = int.fromEnvironment(
  'JOURNEY_START_RADIUS_METERS',
  defaultValue: 500,
);

enum JourneyStartChoice { start, approach, cancel, retry }

Future<LatLng> _currentStartPoint() async {
  final source = JourneyLocationSource();
  if (await source.access(request: true) != JourneyGpsAccess.allowed) {
    throw StateError(
      'GPS no disponible. Revisa el permiso y activa la ubicación.',
    );
  }
  final fix = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      timeLimit: Duration(seconds: 12),
    ),
  );
  if (await source.access() != JourneyGpsAccess.allowed ||
      !fix.latitude.isFinite ||
      !fix.longitude.isFinite ||
      fix.latitude.abs() > 90 ||
      fix.longitude.abs() > 180 ||
      !fix.accuracy.isFinite ||
      fix.accuracy < 0 ||
      fix.accuracy > 60 ||
      DateTime.now().difference(fix.timestamp).abs() >
          const Duration(seconds: 35)) {
    throw StateError('No hay una lectura GPS reciente y precisa.');
  }
  return LatLng(fix.latitude, fix.longitude);
}

Future<JourneyStartChoice> checkJourneyStart(
  BuildContext context,
  LatLng first, {
  num radiusMeters = journeyStartRadiusMeters,
  Future<LatLng> Function()? readPosition,
}) async {
  while (context.mounted) {
    double? meters;
    String? error;
    try {
      final position = await (readPosition ?? _currentStartPoint)();
      meters = const Distance()(position, first);
      if (meters <=
          (radiusMeters.isFinite && radiusMeters > 0 ? radiusMeters : 500))
        return JourneyStartChoice.start;
    } catch (e) {
      error = e is StateError ? e.message.toString() : 'No pudimos obtener el GPS actual. Puedes reintentar o iniciar manualmente.';
    }
    if (!context.mounted) return JourneyStartChoice.cancel;
    final choice = await showDialog<JourneyStartChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Iniciar recorrido'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (meters != null) ...[
              const Text('Distancia hasta la primera parada'),
              const SizedBox(height: 8),
              Text(
                meters < 1000
                    ? '${meters.round()} m'
                    : '${(meters / 1000).toStringAsFixed(1)} km',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              const Text(
                'Estás lejos del punto de inicio. Puedes acercarte antes de iniciar. La distancia es geográfica, no por carretera.',
              ),
            ] else
              Text(error!),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(context, JourneyStartChoice.start),
              child: Text(
                meters == null
                    ? 'Continuar manualmente'
                    : 'Iniciar de todas formas',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => Navigator.pop(
                context,
                meters == null
                    ? JourneyStartChoice.retry
                    : JourneyStartChoice.approach,
              ),
              child: Text(
                meters == null
                    ? 'Reintentar GPS'
                    : 'Acercarme al punto inicial',
              ),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, JourneyStartChoice.cancel),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ),
    );
    if (choice != JourneyStartChoice.retry)
      return choice ?? JourneyStartChoice.cancel;
  }
  return JourneyStartChoice.cancel;
}

