import 'dart:convert';
import 'dart:async';

import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/models/phase_proposal.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/products/data/models/product_model.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/data/services/product_service.dart';
import 'package:proyecto_agro/features/products/data/services/product_storage_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';

class TestSupabase extends SupabaseService {
  TestSupabase(this.testClient);
  final SupabaseClient testClient;
  @override
  SupabaseClient get client => testClient;
  @override
  User? get currentUser => User.fromJson({
    'id': 'owner',
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'aud': 'authenticated',
    'created_at': '2026-01-01T00:00:00Z',
  });
}

class TestStorage extends ProductStorageService {
  bool fail = false;
  int uploads = 0;
  Completer<void>? wait;
  @override
  Future<String> subirImagen(XFile imagen) async {
    uploads++;
    await wait?.future;
    if (fail) throw const ProductUploadException('Fallo de subida');
    return 'https://res.cloudinary.com/example/new.jpg';
  }
}

void main() {
  late List<http.Request> requests;
  late Map<String, dynamic> row;
  late ProductService service;
  late TestStorage storage;
  late SupabaseClient client;
  bool failPhoto = false;
  bool noPhoto = false;
  String role = 'producer';

  setUp(() {
    failPhoto = false;
    noPhoto = false;
    role = 'producer';
    requests = [];
    storage = TestStorage();
    row = {
      'id_producto': 'product-1',
      'id_productor': 'owner',
      'id_categoria': 1,
      'id_fase_actual': 0,
      'nombre_producto': 'Tomates',
      'unidad_medida': 'kg',
      'cantidad_disponible': 10,
      'precio_unitario': 2,
      'estado_publicacion': true,
      'fotografias_producto': [
        {
          'id_fotografia': 'photo-1',
          'url_fotografia': 'https://example.com/old.jpg',
        },
      ],
    };
    client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/agro_plazo_preventa')) {
          return http.Response('15', 200, request: request);
        }
        if (request.url.path.endsWith('/usuarios')) {
          return http.Response(
            jsonEncode({
              'id_usuario': 'owner',
              'tipos_usuario': {'nombre_tipo': role},
            }),
            200,
            request: request,
          );
        }
        if (request.url.path.endsWith('/fases_comercializacion')) {
          return http.Response(
            jsonEncode({'id_fase': 0}),
            200,
            request: request,
          );
        }
        // El refresco de catalogo usa listas, mientras el detalle devuelve un objeto.
        if (request.url.path.endsWith('/categorias_agricolas')) {
          return http.Response('[]', 200, request: request);
        }
        if (request.method == 'GET' &&
            request.url.path.endsWith('/productos') &&
            !request.url.queryParameters.containsKey('id_producto')) {
          return http.Response(jsonEncode([row]), 200, request: request);
        }
        if (request.url.path.endsWith('/fotografias_producto')) {
          if (request.method == 'GET') {
            return http.Response(
              jsonEncode(
                noPhoto
                    ? []
                    : [
                        {'id_fotografia': 'photo-1'},
                      ],
              ),
              200,
              request: request,
            );
          }
          if (failPhoto) {
            return http.Response(
              jsonEncode({'message': 'RLS denied'}),
              403,
              request: request,
            );
          }
          return http.Response(
            jsonEncode({'id_fotografia': 'photo-1'}),
            200,
            request: request,
          );
        }
        if (request.method == 'PATCH') {
          row.addAll(jsonDecode(request.body) as Map<String, dynamic>);
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/productos')) {
          return http.Response(
            jsonEncode({
              ...row,
              'descripcion': (jsonDecode(request.body) as Map)['descripcion'],
            }),
            200,
            request: request,
          );
        }
        return http.Response(jsonEncode(row), 200, request: request);
      }),
    );
    service = ProductService(
      supabaseService: TestSupabase(client),
      storageService: storage,
    );
  });
  tearDown(() async => client.dispose());

  ProductModel edited() => ProductModel.fromJson(row).copyWith(
    nombreProducto: 'Tomates nuevos',
    precioUnitario: 0,
    idFaseActual: 1,
  );

  test('crea, edita y elimina la descripción sin modificar la fase', () async {
    final repository = ProductsRepository(
      supabaseService: TestSupabase(client),
      storageService: storage,
    );
    await repository.createPreorderProduct(
      name: 'Tomates',
      description: '  Frescos, de caña  ',
      estimatedHarvestDate: phaseToday(),
      unit: ProductUnit.kg,
      categoryId: 1,
      quantity: 10,
      price: 2,
    );
    final insertion = requests.firstWhere(
      (r) => r.method == 'POST' && r.url.path.endsWith('/productos'),
    );
    expect(jsonDecode(insertion.body)['descripcion'], 'Frescos, de caña');
    await repository.updateProduct(
      productId: 'product-1',
      name: 'Tomates',
      description: 'Cosecha de mañana',
      categoryId: 1,
      quantity: 10,
      price: 2,
      unit: ProductUnit.kg,
      isPublished: true,
    );
    expect(row['descripcion'], 'Cosecha de mañana');
    await repository.updateProduct(
      productId: 'product-1',
      name: 'Tomates',
      description: '  ',
      categoryId: 1,
      quantity: 10,
      price: 2,
      unit: ProductUnit.kg,
      isPublished: true,
    );
    expect(row['descripcion'], isNull);
    expect(row['id_fase_actual'], 0);
  });

  test(
    'rechaza descripción mayor de 500 caracteres antes de escribir',
    () async {
      final repository = ProductsRepository(
        supabaseService: TestSupabase(client),
      );
      await expectLater(
        repository.createPreorderProduct(
          name: 'Tomates',
          description: 'ñ' * 501,
          unit: ProductUnit.kg,
          categoryId: 1,
          quantity: 10,
          price: 2,
        ),
        throwsA(isA<ProductPublicationException>()),
      );
      expect(
        requests.where(
          (r) => r.method == 'POST' && r.url.path.endsWith('/productos'),
        ),
        isEmpty,
      );
    },
  );

  test(
    'la creacion de preventas mantiene las inserciones de producto y foto',
    () async {
      final repository = ProductsRepository(
        supabaseService: TestSupabase(client),
        storageService: storage,
      );
      await repository.createPreorderProduct(
        name: 'Tomates',
        estimatedHarvestDate: phaseToday(),
        unit: ProductUnit.kg,
        categoryId: 1,
        quantity: 10,
        price: 2,
        image: XFile('test.jpg'),
      );
      final inserts = requests
          .where(
            (r) =>
                r.method == 'POST' &&
                (r.url.path.endsWith('/productos') ||
                    r.url.path.endsWith('/fotografias_producto')),
          )
          .toList();
      expect(inserts, hasLength(2));
      expect(jsonDecode(inserts.first.body)['id_fase_actual'], 0);
      expect(jsonDecode(inserts.last.body)['id_producto'], 'product-1');
      expect(
        requests.any((r) => r.method == 'PATCH' || r.method == 'DELETE'),
        isFalse,
      );
    },
  );

  test(
    'actualiza el mismo ID y propietario, conserva fase y fotografias',
    () async {
      final result = await service.updateProduct(edited());
      final write = requests.singleWhere((r) => r.method == 'PATCH');
      expect(write.url.queryParameters['id_producto'], 'eq.product-1');
      expect(write.url.queryParameters['id_productor'], 'eq.owner');
      final payload = jsonDecode(write.body) as Map<String, dynamic>;
      expect(payload.containsKey('id_fase_actual'), isFalse);
      expect(payload.containsKey('id_productor'), isFalse);
      expect(row['id_fase_actual'], 0);
      expect(result.precioUnitario, 0);
      expect(result.imagenUrl, 'https://example.com/old.jpg');
      expect(
        requests.any((r) => r.method == 'POST' || r.method == 'DELETE'),
        isFalse,
      );
      expect(
        requests.any((r) => r.url.path.endsWith('/fotografias_producto')),
        isFalse,
      );
    },
  );

  test('rechaza productos ajenos sin escribir', () async {
    row['id_productor'] = 'another-owner';
    await expectLater(
      service.updateProduct(edited()),
      throwsA(isA<ProductEditException>()),
    );
    expect(requests.every((r) => r.method == 'GET'), isTrue);
  });

  // El servicio sigue comprobando el rol aunque el propietario coincida con el usuario.
  test('un comprador propietario no puede editar', () async {
    role = 'buyer';
    await expectLater(
      service.updateProduct(edited()),
      throwsA(isA<ProductEditException>()),
    );
    expect(requests.every((r) => r.method == 'GET'), isTrue);
  });

  test('el repositorio rechaza propiedad ajena y unidad ausente', () async {
    final repo = ProductsRepository(supabaseService: TestSupabase(client));
    row['id_productor'] = 'other';
    await expectLater(
      repo.updateProduct(
        productId: 'product-1',
        name: 'Tomates',
        categoryId: 1,
        quantity: 5,
        price: 2,
        unit: ProductUnit.kg,
        isPublished: true,
      ),
      throwsA(isA<ProductEditException>()),
    );
    requests.clear();
    await expectLater(
      repo.updateProduct(
        productId: 'product-1',
        name: 'Tomates',
        categoryId: 1,
        quantity: 5,
        price: 2,
        isPublished: true,
      ),
      throwsA(isA<ProductEditException>()),
    );
    expect(requests, isEmpty);
  });

  test(
    'quitar fecha envia NULL sin crear otro producto ni tocar sus fotografias',
    () async {
      row['fecha_estimada_cosecha'] = '2030-01-15';
      final repo = ProductsRepository(supabaseService: TestSupabase(client));
      await repo.updateProduct(
        productId: 'product-1',
        name: 'Tomates',
        categoryId: 1,
        quantity: 5,
        price: 2,
        unit: ProductUnit.lb,
        isPublished: true,
      );
      final write = requests.singleWhere((r) => r.method == 'PATCH');
      expect(jsonDecode(write.body)['fecha_estimada_cosecha'], isNull);
      expect(jsonDecode(write.body)['unidad_medida'], 'lb');
      expect(
        requests.any((r) => r.method == 'POST' || r.method == 'DELETE'),
        isFalse,
      );
    },
  );

  test(
    'el ViewModel bloquea un segundo guardado mientras se sube la fotografia',
    () async {
      storage.wait = Completer<void>();
      final vm = ProductsViewModel(
        productsRepository: ProductsRepository(
          supabaseService: TestSupabase(client),
          storageService: storage,
        ),
      );
      Future<bool> save() => vm.updateProduct(
        productId: 'product-1',
        name: 'Tomates',
        categoryId: 1,
        quantity: 5,
        price: 2,
        unit: ProductUnit.kg,
        isPublished: true,
        image: XFile('test.jpg'),
      );
      final pending = save();
      expect(vm.isSubmitting, isTrue);
      expect(await save(), isFalse);
      storage.wait!.complete();
      expect(await pending, isTrue);
      expect(storage.uploads, 1);
      expect(
        requests.where(
          (r) => r.method == 'PATCH' && r.url.path.endsWith('/productos'),
        ),
        hasLength(1),
      );
      vm.dispose();
    },
  );

  test('rechaza valores no finitos antes de guardar', () async {
    await expectLater(
      service.updateProduct(edited().copyWith(precioUnitario: double.nan)),
      throwsA(isA<ProductEditException>()),
    );
    expect(requests.every((r) => r.method == 'GET'), isTrue);
  });

  test(
    'un fallo de subida no modifica el producto ni las fotografias',
    () async {
      storage.fail = true;
      await expectLater(
        service.updateProduct(edited(), image: XFile('test.jpg')),
        throwsA(isA<ProductUploadException>()),
      );
      expect(requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test('reemplaza la relacion existente sin borrar fotografias', () async {
    final result = await service.updateProduct(
      edited(),
      image: XFile('test.jpg'),
    );
    final photoWrite = requests.singleWhere(
      (r) =>
          r.method == 'PATCH' && r.url.path.endsWith('/fotografias_producto'),
    );
    expect(photoWrite.url.queryParameters['id_fotografia'], 'eq.photo-1');
    expect(result.imagenUrl, 'https://res.cloudinary.com/example/new.jpg');
    expect(requests.any((r) => r.method == 'DELETE'), isFalse);
  });

  test('un producto sin fotografia recibe una sola relacion nueva', () async {
    noPhoto = true;
    row['fotografias_producto'] = <Object>[];
    await service.updateProduct(edited(), image: XFile('test.jpg'));
    final inserts = requests.where((r) => r.method == 'POST').toList();
    expect(inserts, hasLength(1));
    expect(inserts.single.url.path, endsWith('/fotografias_producto'));
    expect(jsonDecode(inserts.single.body)['id_producto'], 'product-1');
  });

  test(
    'informa del guardado parcial si falla la relacion y no borra la anterior',
    () async {
      failPhoto = true;
      await expectLater(
        service.updateProduct(edited(), image: XFile('test.jpg')),
        throwsA(isA<ProductEditException>()),
      );
      expect(row['nombre_producto'], 'Tomates nuevos');
      expect(requests.any((r) => r.method == 'DELETE'), isFalse);
    },
  );
  // El formulario de metadatos puede guardar un producto agotado sin enviar el libro.
  test(
    'la edición de metadatos omite cantidad y unidad con saldo cero',
    () async {
      row['cantidad_disponible'] = 0;
      final product = ProductModel.fromJson(row)
          .copyWith(nombreProducto: 'Tomates maduros');
      await service.updateProduct(product, updateInventoryFields: false);
      final patch = requests.singleWhere(
        (request) => request.method == 'PATCH',
      );
      final sent = jsonDecode(patch.body) as Map<String, dynamic>;
      expect(sent['nombre_producto'], 'Tomates maduros');
      expect(sent.containsKey('cantidad_disponible'), isFalse);
      expect(sent.containsKey('unidad_medida'), isFalse);
    },
  );
}
