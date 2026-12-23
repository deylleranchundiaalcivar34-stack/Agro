import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/features/products/data/models/product_initial_phase.dart';
import 'package:proyecto_agro/features/products/data/models/phase_proposal.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';

import 'product_delete_test.dart' show DeleteTestSupabase;

void main() {
  for (final phase in ProductInitialPhase.values) {
    test(
      'crea ${phase.label}, refresca Mis publicaciones y permite avanzar',
      () async {
        final phaseId = phase == ProductInitialPhase.preorder ? 31 : 701;
        final harvest = phaseToday().add(const Duration(days: 15));
        Map<String, dynamic>? row;
        final client = SupabaseClient(
          'https://example.supabase.co',
          'fake',
          httpClient: MockClient((r) async {
            Object body;
            if (r.url.path.endsWith('/usuarios')) {
              body = {
                'id_usuario': 'owner',
                'tipos_usuario': {'nombre_tipo': 'producer'},
              };
            } else if (r.url.path.endsWith('/agro_plazo_preventa')) {
              body = 15;
            } else if (r.url.path.endsWith('/fases_comercializacion')) {
              final name = r.url.queryParameters['nombre_fase']!;
              body = {
                'id_fase': name.contains('Canales alternativos')
                    ? 909
                    : name.contains('Venta directa')
                    ? 701
                    : 31,
              };
            } else if (r.url.path.endsWith(
              '/agro_pasar_a_canales_alternativos',
            )) {
              expect(row!['id_fase_actual'], 701);
              final data = jsonDecode(r.body) as Map;
              expect(data['p_fase_esperada'], 701);
              row!.addAll({
                'id_fase_actual': 909,
                'cantidad_disponible': data['p_cantidad'],
                'precio_unitario': data['p_precio'],
                'fase': {'nombre_fase': 'Canales alternativos'},
              });
              body = {
                ...row!,
                'fase_anterior': 701,
                'historial_registrado': true,
              };
            } else if (r.method == 'POST' &&
                r.url.path.endsWith('/productos')) {
              final data = jsonDecode(r.body) as Map<String, dynamic>;
              expect(data['id_productor'], 'owner');
              expect(data['id_fase_actual'], phaseId);
              expect(
                data['fecha_estimada_cosecha'],
                phase == ProductInitialPhase.preorder
                    ? phaseDate(harvest)
                    : null,
              );
              row = {
                ...data,
                'id_producto': 'p1',
                'categoria': {'nombre_categoria': 'Hortalizas'},
                'fase': {'nombre_fase': phase.label},
                'fotografias_producto': [],
              };
              body = {'id_producto': 'p1'};
            } else if (r.url.path.endsWith('/categorias_agricolas')) {
              body = [];
            } else {
              body = r.url.queryParameters.containsKey('id_producto')
                  ? row!
                  : [if (row != null) row!];
            }
            return http.Response(jsonEncode(body), 200, request: r);
          }),
        );
        addTearDown(client.dispose);
        final vm = ProductsViewModel(
          productsRepository: ProductsRepository(
            supabaseService: DeleteTestSupabase(client),
          ),
        );
        addTearDown(vm.dispose);
        await vm.loadMyPublications();
        expect(
          await vm.createPreorderProduct(
            initialPhase: phase,
            name: 'Tomates',
            categoryId: 1,
            quantity: 8,
            price: 2,
            unit: ProductUnit.kg,
            estimatedHarvestDate: harvest,
          ),
          isTrue,
        );
        expect(vm.myProducts.single.phaseId, phaseId);
        expect(vm.myProducts.single.phaseName, phase.label);
        if (phase == ProductInitialPhase.directSale) {
          final updated = await vm.transitionToAlternativeChannels(
            vm.myProducts.single,
            quantity: 5,
            price: 3,
          );
          expect(updated?.phaseId, 909);
          expect(vm.myProducts.single.phaseId, 909);
        }
      },
    );
  }
}
