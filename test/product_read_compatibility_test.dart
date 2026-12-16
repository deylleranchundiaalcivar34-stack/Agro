// Regresiones de lectura de publicaciones con la unidad opcional.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';

import 'product_delete_test.dart' show DeleteTestSupabase;

void main() {
  // El esquema previo conserva relaciones y productos visibles u ocultos del propietario.
  final row = <String, dynamic>{
    'id_producto': 'p1',
    'id_productor': 'owner',
    'id_categoria': 1,
    'id_fase_actual': 1,
    'nombre_producto': 'Tomates',
    'cantidad_disponible': 5,
    'precio_unitario': 2,
    'estado_publicacion': false,
    'categoria': {'nombre_categoria': 'Hortalizas'},
    'fase': {'nombre_fase': 'Preventa'},
    'fotografias_producto': [],
  };

  // La lectura del administrador utiliza el catálogo propio con la sesión habitual.
  test('Mis publicaciones del administrador solo consulta su UUID', () async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'fake',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        expect(request.method, 'GET');
        if (request.url.path.endsWith('/usuarios')) {
          return http.Response(
            jsonEncode({
              'id_usuario': 'owner',
              'tipos_usuario': {'nombre_tipo': 'admin'},
            }),
            200,
            request: request,
          );
        }
        expect(request.url.path, endsWith('/productos'));
        expect(request.url.queryParameters['id_productor'], 'eq.owner');
        return http.Response(jsonEncode([row]), 200, request: request);
      }),
    );
    addTearDown(client.dispose);
    final repository = ProductsRepository(
      supabaseService: DeleteTestSupabase(client),
    );
    expect((await repository.getMyProducts()).single.producerId, 'owner');
  });

  test(
    'la supervisión excluye lotes ocultos incluso si pertenecen al usuario',
    () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'fake',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          expect(request.url.queryParameters['estado_publicacion'], 'eq.true');
          expect(request.url.queryParameters['id_producto'], 'eq.p1');
          return http.Response(jsonEncode(row), 200, request: request);
        }),
      );
      addTearDown(client.dispose);
      final repository = ProductsRepository(
        supabaseService: DeleteTestSupabase(client),
      );
      expect(await repository.getPublishedProduct('p1'), isNull);
    },
  );

  // Prueba columnas ausentes de forma independiente y en ambos ordenes de respuesta.
  for (final missing in [
    <String>[],
    ['unidad_medida'],
  ]) {
    test(
      'Mis publicaciones compatible con columnas ausentes: $missing',
      () async {
        final requests = <http.Request>[];
        final client = SupabaseClient(
          'https://example.supabase.co',
          'fake',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((r) async {
            requests.add(r);
            if (r.url.path.endsWith('/usuarios')) {
              return http.Response(
                jsonEncode({
                  'id_usuario': 'owner',
                  'tipos_usuario': {'nombre_tipo': 'producer'},
                }),
                200,
                request: r,
              );
            }
            expect(r.url.path, endsWith('/productos'));
            expect(r.url.queryParameters['id_productor'], 'eq.owner');
            expect(
              r.url.queryParameters.containsKey('estado_publicacion'),
              isFalse,
            );
            expect(r.url.queryParameters['order'], 'created_at.desc.nullslast');
            final select = r.url.queryParameters['select']!;
            expect(
              select,
              contains('categoria:categorias_agricolas(nombre_categoria)'),
            );
            expect(
              select,
              contains('fase:fases_comercializacion(nombre_fase)'),
            );
            expect(
              select,
              contains('fotografias_producto(id_fotografia,url_fotografia)'),
            );
            final absent = missing.where(select.contains).firstOrNull;
            if (absent != null) {
              return http.Response(
                jsonEncode({
                  'code': '42703',
                  'message': 'column productos.$absent does not exist',
                }),
                400,
                request: r,
              );
            }
            return http.Response(
              jsonEncode([
                {
                  ...row,
                  if (!missing.contains('unidad_medida')) 'unidad_medida': 'kg',
                },
              ]),
              200,
              request: r,
            );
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
        expect(vm.myStatus, ProductsStatus.ready);
        expect(vm.myProducts.single.id, 'p1');
        expect(
          vm.myProducts.single.unit == null,
          missing.contains('unidad_medida'),
        );
        expect(
          requests.where((r) => r.url.path.endsWith('/productos')),
          hasLength(missing.length + 1),
        );
      },
    );
  }

  // Los diagnosticos distinguen perfil, productos y categorias sin exponer respuesta ni sesion.
  for (final table in ['usuarios', 'productos', 'categorias_agricolas']) {
    test('diagnostico seguro de lectura: $table', () async {
      final logs = <String>[];
      final previous = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = previous);
      final client = SupabaseClient(
        'https://example.supabase.co',
        'fake',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((r) async {
          if (r.url.path.endsWith('/$table')) {
            return http.Response(
              jsonEncode({
                'code': '42501',
                'message':
                    'permission denied for table $table "dato privado" persona@example.com',
                'details': 'detalle secreto',
                'hint': 'token secreto',
              }),
              403,
              request: r,
            );
          }
          return http.Response(
            jsonEncode(
              r.url.path.endsWith('/usuarios')
                  ? {
                      'id_usuario': 'owner',
                      'tipos_usuario': {'nombre_tipo': 'producer'},
                    }
                  : [],
            ),
            200,
            request: r,
          );
        }),
      );
      addTearDown(client.dispose);
      final vm = ProductsViewModel(
        productsRepository: ProductsRepository(
          supabaseService: DeleteTestSupabase(client),
        ),
      );
      addTearDown(vm.dispose);
      if (table == 'categorias_agricolas') {
        await vm.loadCatalogue();
        expect(vm.catalogueStatus, ProductsStatus.ready);
        expect(vm.categoryError, isNotNull);
        expect(vm.categories, isEmpty);
        // El fallo del filtro de categorias no impide cargar las publicaciones propias.
        await vm.loadMyPublications();
        expect(vm.myStatus, ProductsStatus.ready);
      } else {
        await vm.loadMyPublications();
        expect(vm.myStatus, ProductsStatus.error);
      }
      final output = logs.join('\n');
      expect(
        output,
        contains(
          table == 'usuarios'
              ? 'getMyProducts / perfil y rol'
              : table == 'productos'
              ? 'getMyProducts / productos y relaciones'
              : 'getCategories / categorias_agricolas',
        ),
      );
      expect(
        output,
        contains('code=42501; message=permission denied for table $table'),
      );
      for (final secret in [
        'dato privado',
        'persona@example.com',
        'detalle secreto',
        'token secreto',
      ]) {
        expect(output, isNot(contains(secret)));
      }
    });
  }
}
