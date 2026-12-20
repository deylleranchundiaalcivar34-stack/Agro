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
      final detail = e.details;
      final code = detail is Map ? detail['code'] : null;
      final index = detail is Map ? detail['waypointIndex'] : null;
      if (code == 'WAYPOINT_NOT_ROUTABLE') {
        final label = index is int && index >= 0 && index < points.length
            ? ' ${String.fromCharCode(65 + index)}'
            : '';
        throw StateError(
          'La parada$label no está cerca de una vía transitable. Usa «Cambiar ubicación en mapa».',
        );
      }
      if (code == 'NO_ROUTE') {
        throw StateError(
          'No hay conexión por carretera entre las paradas. Revisa accesos y restricciones.',
        );
      }
      if (code == 'MISSING_SEGMENTS') {
        throw StateError(
          'El servicio no devolvió los tramos completos. Reintenta.',
        );
      }
      if (code == 'PROVIDER_AUTH') {
        throw StateError(
          'El servicio de rutas requiere revisar su configuración.',
        );
      }
      throw StateError(switch (e.status) {
        401 || 403 => 'Inicia sesión para calcular el recorrido.',
        429 => 'Límite de consultas alcanzado. Intenta más tarde.',
        400 =>
          'Revisa las paradas. El servicio no pudo calcular este recorrido.',
        503 => 'El servicio de rutas no está disponible en este momento.',
        _ => 'No se pudo obtener el recorrido del proveedor. Reintenta.',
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
