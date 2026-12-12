import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../models/journey_calculation.dart';

class JourneyRouteRepository {
  JourneyRouteRepository({SupabaseService? service})
    : _service = service ?? SupabaseService();
  final SupabaseService _service;
  Future<JourneyCalculation> calculate(List<LatLng> points) async {
    if (points.length < 2 || points.length > 12) {
      throw const FormatException('Selecciona de 2 a 12 puntos.');
    }
    final owner = _service.currentUser?.id;
    if (owner == null) {
      throw StateError('Inicia sesión para calcular el recorrido.');
    }
    try {
      final response = await _service.client.functions
          .invoke(
            'calculate-route',
            body: {
              'waypoints': [
                for (final p in points)
                  {'latitude': p.latitude, 'longitude': p.longitude},
              ],
            },
          )
          .timeout(const Duration(seconds: 25));
      if (_service.currentUser?.id != owner) {
        throw StateError('La sesión cambió.');
      }
      return JourneyCalculation.fromMap(
        Map<String, dynamic>.from(response.data as Map),
        points,
      );
    } on TimeoutException {
      throw StateError(
        'El servicio tardó demasiado. Reintenta cuando tengas conexión.',
      );
    } on FunctionException catch (e) {
      throw StateError(switch (e.status) {
        401 || 403 => 'Inicia sesión para calcular el recorrido.',
        429 => 'Límite de consultas alcanzado. Intenta más tarde.',
        400 =>
          'Revisa las paradas. El servicio no pudo calcular este recorrido.',
        _ => 'No se encontró una ruta por carretera. Revisa las paradas o reintenta.',
      });
    } on FormatException {
      throw const FormatException(
        'La respuesta de rutas está incompleta. Reintenta.',
      );
    } on StateError {
      rethrow;
    } catch (_) {
      throw StateError(
        'No se pudo conectar con el servicio de rutas. Reintenta.',
      );
    }
  }
}
