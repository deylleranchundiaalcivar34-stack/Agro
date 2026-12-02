import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_products_service.dart';

class _Supabase extends SupabaseService {
  _Supabase(this.testClient);
  final SupabaseClient testClient;
  @override
  SupabaseClient get client => testClient;
}

void main() {
  test('el servicio envía filtros y propaga una denegación simulada', () async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test',
      httpClient: MockClient((request) async {
        expect(request.url.path, endsWith('/rpc/agro_admin_listar_productos'));
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['p_busqueda'], 'piña');
        expect(body['p_categoria'], 1);
        expect(body['p_fase'], 'Preventa');
        expect(body['p_visible'], false);
        expect(body['p_desplazamiento'], 25);
        return http.Response(
          jsonEncode({'code': '42501', 'message': 'denegado'}),
          403,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    final service = AdminProductsService(_Supabase(client));
    await expectLater(
      service.fetch(
        query: 'piña',
        category: 1,
        phase: 'Preventa',
        visible: false,
        offset: 25,
        limit: 25,
      ),
      throwsA(
        isA<PostgrestException>().having((e) => e.code, 'código', '42501'),
      ),
    );
  });
}
