import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/features/products/data/models/phase_proposal.dart';
import 'package:proyecto_agro/features/products/data/models/product_initial_phase.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';

import 'product_delete_test.dart' show DeleteTestSupabase;

void main() {
  for (final scenario in [
    'missing',
    'past',
    'beyond',
    'valid',
    'direct',
    'unavailable',
  ]) {
    test('publicación y límite autorizado: $scenario', () async {
      final inserts = <Map<String, dynamic>>[];
      var policyCalls = 0;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          final endpoint = request.url.pathSegments.last;
          Object response = [];
          if (endpoint == 'usuarios') {
            response = {
              'id_usuario': 'owner',
              'tipos_usuario': {'nombre_tipo': 'producer'},
            };
          } else if (endpoint == 'agro_plazo_preventa') {
            policyCalls++;
            if (scenario == 'unavailable') {
              throw http.ClientException('offline');
            }
            response = 5;
          } else if (endpoint == 'fases_comercializacion') {
            response = {'id_fase': scenario == 'direct' ? 2 : 1};
          } else if (endpoint == 'productos' && request.method == 'POST') {
            inserts.add(jsonDecode(request.body) as Map<String, dynamic>);
            response = {'id_producto': 'new-product'};
          }
          return http.Response(jsonEncode(response), 200, request: request);
        }),
      );
      addTearDown(client.dispose);
      final repository = ProductsRepository(
        supabaseService: DeleteTestSupabase(client),
      );
      final today = phaseToday();
      final date = switch (scenario) {
        'missing' || 'direct' => null,
        'past' => today.subtract(const Duration(days: 1)),
        'beyond' => today.add(const Duration(days: 6)),
        _ => today.add(const Duration(days: 5)),
      };
      final publication = repository.createPreorderProduct(
        initialPhase: scenario == 'direct'
            ? ProductInitialPhase.directSale
            : ProductInitialPhase.preorder,
        name: 'Tomates',
        categoryId: 1,
        quantity: 5,
        price: 2,
        unit: ProductUnit.kg,
        estimatedHarvestDate: date,
      );
      if (scenario == 'valid' || scenario == 'direct') {
        expect(await publication, 'new-product');
        expect(
          inserts.single['fecha_estimada_cosecha'],
          date == null ? null : phaseDate(date),
        );
      } else {
        await expectLater(publication, throwsA(isA<Exception>()));
        expect(inserts, isEmpty);
      }
      expect(
        policyCalls,
        scenario == 'direct' || scenario == 'missing' ? 0 : 1,
      );
    });
  }
}
