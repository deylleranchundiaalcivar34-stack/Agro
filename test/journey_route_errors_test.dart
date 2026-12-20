import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_route_repository.dart';

class _Service extends SupabaseService {
  _Service(this.client);
  @override
  final SupabaseClient client;
  @override
  User? get currentUser => User.fromJson({
    'id': 'qa',
    'aud': 'authenticated',
    'app_metadata': <String,dynamic>{},
    'user_metadata': <String,dynamic>{},
    'created_at': '2026-01-01T00:00:00Z',
  });
}

void main() {
  for (final item in [
    (422, {'code': 'WAYPOINT_NOT_ROUTABLE', 'waypointIndex': 1}, 'parada B'),
    (422, {'code': 'NO_ROUTE'}, 'conexión por carretera'),
    (502, {'code': 'MISSING_SEGMENTS'}, 'tramos completos'),
    (503, {'code': 'PROVIDER_AUTH'}, 'configuración'),
    (429, {'error': 'limit'}, 'Límite de consultas'),
    (502, {'error': 'unavailable'}, 'proveedor'),
  ]) {
    test(
      'el error ${item.$2} no se transforma en una ruta inexistente',
      () async {
        final client = SupabaseClient(
          'https://qa.supabase.co',
          'qa-public',
          httpClient: MockClient((request) async {
            expect(jsonDecode(request.body), {
              'waypoints': [
                {'latitude': -1.67, 'longitude': -78.65},
                {'latitude': -1.68, 'longitude': -78.64},
              ],
            });
            return http.Response(
              jsonEncode(item.$2),
              item.$1,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        addTearDown(client.dispose);
        await expectLater(
          JourneyRouteRepository(service: _Service(client)).calculate([
            const LatLng(-1.67, -78.65),
            const LatLng(-1.68, -78.64),
          ]),
          throwsA(predicate((e) => e.toString().contains(item.$3))),
        );
      },
    );
  }
}
