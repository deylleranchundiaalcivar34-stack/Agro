import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/map/data/repositories/route_preview_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RouteService extends SupabaseService {
  _RouteService(this.client);
  @override
  final SupabaseClient client;
}

void main() {
  for (final status in [200, 401, 429, 502, 503]) {
    test('calculate-route conserva el contrato HTTP $status', () async {
      final client = SupabaseClient(
        'https://supabase.example',
        'public-test',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/functions/v1/calculate-route');
          expect(jsonDecode(request.body), {
            'origin': {'latitude': -1.24, 'longitude': -78.63},
            'destination': {'latitude': -1.26, 'longitude': -78.5},
          });
          return http.Response(
            jsonEncode(
              status == 200
                  ? {
                      'points': [
                        {'latitude': -1.24, 'longitude': -78.63},
                        {'latitude': -1.26, 'longitude': -78.5},
                      ],
                      'distanceMeters': 35300,
                      'durationSeconds': 2460,
                    }
                  : {'error': 'Fallo controlado'},
            ),
            status,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repository = RoutePreviewRepository(
        supabaseService: _RouteService(client),
      );
      final result = repository.calculate(
        originLatitude: -1.24,
        originLongitude: -78.63,
        destinationLatitude: -1.26,
        destinationLongitude: -78.5,
      );
      if (status == 200) {
        final route = await result;
        expect(route.points.length, 2);
        expect(route.distanceKilometers, 35.3);
        expect(route.durationMinutes, 41);
      } else {
        final message = switch (status) {
          401 => 'Inicia sesión',
          429 => 'límite de consultas',
          503 => 'servicio de rutas',
          _ => 'No se pudo calcular',
        };
        await expectLater(
          result,
          throwsA(predicate((e) => e.toString().contains(message))),
        );
      }
    });
  }
}
