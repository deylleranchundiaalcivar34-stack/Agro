import 'package:proyecto_agro/features/products/data/models/product_phase.dart';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/network/marketplace_revision.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/catalogue_paging_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';

AgriculturalProduct product(int i) => AgriculturalProduct(
  id: 'p$i',
  producerId: 'producer',
  categoryId: 1,
  phaseId: 1,
  name: 'Mora $i',
  availableQuantity: 5,
  unitPrice: 2,
  isPublished: true,
  categoryName: 'Frutas',
  phaseName: 'Preventa',
);

class Pages extends ProductsRepository {
  Pages() : super(supabaseService: SupabaseService());
  String? account = 'a';
  @override
  String? get currentUserId => account;
  final calls = <(int, String, String?, String?)>[];
  final resultFilters = <List<String>?>[];
  final phaseFilters = <ProductPhase?>[];
  Future<List<AgriculturalProduct>> Function(int, String)? response;
  @override
  Future<List<AgriculturalProduct>> getCataloguePage({
    int offset = 0,
    String query = '',
    String? category,
    ProductPhase? phase,
    String? excludedProducer,
    List<String>? productIds,
  }) async {
    calls.add((offset, query, category, excludedProducer));
    resultFilters.add(productIds);
    phaseFilters.add(phase);
    if (response != null) return response!(offset, query);
    return List.generate(61, product).skip(offset).take(25).toList();
  }
}

class Service extends SupabaseService {
  Service(this.client);
  @override
  final SupabaseClient client;
}

void main() {
  test('la fase se filtra en servidor antes de paginar y conserva las restricciones', () async {
    final client = SupabaseClient('https://supabase.example', 'test',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('categorias_agricolas')) {
          return http.Response('[]', 200, request: request);
        }
        final params = request.url.queryParameters;
        expect(params['fase.nombre_fase'], 'eq.Canales alternativos');
        expect(params['select'], contains('fase:fases_comercializacion!inner('));
        expect(params['select'], contains('categoria:categorias_agricolas!inner('));
        expect(params['estado_publicacion'], 'eq.true');
        expect(params['id_productor'], 'neq.own');
        expect(params['offset'], '24');
        expect(params['limit'], '25');
        expect(params['or'], contains('Mora'));
        return http.Response('[]', 200, request: request);
      }));
    addTearDown(client.dispose);
    await ProductsRepository(supabaseService: Service(client)).getCataloguePage(
      phase: ProductPhase.alternativeChannels, category: 'Frutas', query: 'Mora',
      offset: 24, excludedProducer: 'own');
  });

  for (final status in [401, 403]) {
    test('una denegación $status no reintenta con un catálogo más amplio', () async {
      var calls = 0;
      final client = SupabaseClient('https://supabase.example', 'test',
        httpClient: MockClient((request) async {
          calls++;
          expect(request.url.queryParameters['fase.nombre_fase'], 'eq.Preventa');
          return http.Response('{"code":"42501","message":"Acceso denegado"}', status,
            request: request);
        }));
      addTearDown(client.dispose);
      await expectLater(ProductsRepository(supabaseService: Service(client))
        .getCataloguePage(phase: ProductPhase.presale), throwsA(isA<PostgrestException>()));
      expect(calls, 1);
    });
  }

  test('fase en caché, páginas siguientes y respuestas antiguas aisladas', () async {
    final repo = Pages();
    final vm = CataloguePagingViewModel(repo);
    addTearDown(vm.dispose);
    await vm.load(phase: ProductPhase.presale);
    await vm.next();
    expect(repo.phaseFilters, [ProductPhase.presale, ProductPhase.presale]);
    expect(repo.calls.last.$1, 24);
    final slow = Completer<List<AgriculturalProduct>>();
    repo.response = (_, _) => slow.future;
    final stale = vm.load(phase: ProductPhase.directSale);
    repo.response = (_, _) async => [product(99)];
    await vm.load(phase: ProductPhase.alternativeChannels);
    slow.complete([product(1)]);
    await stale;
    expect(vm.items.map((p) => p.id), ['p99']);
    expect(vm.phase, ProductPhase.alternativeChannels);
    final calls = repo.calls.length;
    await vm.load(phase: ProductPhase.alternativeChannels);
    expect(repo.calls.length, calls);
    await vm.load();
    expect(repo.phaseFilters.last, isNull);
  });
  test('resultados del asistente no usan la página general en caché', () async {
    const id = '00000000-0000-0000-0000-000000000002';
    final repo = Pages()..response = ((_, _) async => []);
    final vm = CataloguePagingViewModel(repo, seed: [product(0)], productIds: const [id]);
    addTearDown(vm.dispose);
    expect(vm.items, isEmpty);
    await vm.load();
    expect(repo.resultFilters.single, [id]);
    expect(vm.items, isEmpty);
  });

  test('reconsulta solo IDs validados sin ampliar filtros inválidos al catálogo', () async {
    const id = '00000000-0000-0000-0000-000000000002';
    var calls = 0;
    final client = SupabaseClient('https://supabase.example', 'test', httpClient: MockClient((request) async {
      calls++;
      expect(request.url.queryParameters['id_producto'], 'in.("$id")');
      expect(request.url.queryParameters['estado_publicacion'], 'eq.true');
      return http.Response('[]', 200, request: request);
    }));
    addTearDown(client.dispose);
    final repo = ProductsRepository(supabaseService: Service(client));
    await repo.getCataloguePage(productIds: const [id]);
    expect(await repo.getCataloguePage(productIds: const []), isEmpty);
    expect(await repo.getCataloguePage(productIds: const ['/admin']), isEmpty);
    expect(calls, 1);
  });

  test('pagina 24 filas, deduplica cargas y conserva filtros en las siguientes paginas', () async {
    final repo = Pages();
    final vm = CataloguePagingViewModel(repo);
    addTearDown(vm.dispose);
    await Future.wait([
      vm.load(query: 'Mora', category: 'Frutas', excludedProducer: 'own'),
      vm.load(query: 'Mora', category: 'Frutas', excludedProducer: 'own'),
    ]);
    expect(repo.calls.length, 1);
    expect(vm.items.length, 24);
    expect(vm.hasMore, true);
    await Future.wait([vm.next(), vm.next()]);
    expect(vm.items.length, 48);
    await vm.next();
    expect(vm.items.length, 61);
    expect(vm.hasMore, false);
    expect(repo.calls.map((c) => c.$1), [0, 24, 48]);
    expect(
      repo.calls.every(
        (c) => c.$2 == 'Mora' && c.$3 == 'Frutas' && c.$4 == 'own',
      ),
      true,
    );
    expect(vm.items.map((p) => p.id).toSet().length, 61);
  });
  test(
    'reutiliza semilla, caduca, invalida y aisla cambios de cuenta',
    () async {
      final repo = Pages();
      var now = DateTime.utc(2026, 12, 9);
      final vm = CataloguePagingViewModel(
        repo,
        seed: List.generate(25, product),
        clock: () => now,
      );
      addTearDown(vm.dispose);
      await vm.load(excludedProducer: 'a');
      expect(repo.calls, isEmpty);
      now = now.add(const Duration(seconds: 31));
      await vm.load(excludedProducer: 'a');
      expect(repo.calls.length, 1);
      MarketplaceRevision.invalidate();
      await vm.load(excludedProducer: 'a');
      expect(repo.calls.length, 2);
      repo.account = 'b';
      expect(vm.items, isEmpty);
      await vm.load();
      expect(repo.calls.length, 3);
    },
  );
  test('descarta respuestas atrasadas y mantiene una pagina al fallar la siguiente', () async {
    final repo = Pages();
    final first = Completer<List<AgriculturalProduct>>();
    repo.response = (offset, query) =>
        query == 'vieja' ? first.future : Future.value([product(99)]);
    final vm = CataloguePagingViewModel(repo);
    addTearDown(vm.dispose);
    final old = vm.load(query: 'vieja');
    await vm.load(query: 'nueva');
    first.complete([product(1)]);
    await old;
    expect(vm.items.single.id, 'p99');
    repo.response = (offset, query) async {
      if (offset > 0) throw StateError('sin red');
      return List.generate(25, product);
    };
    await vm.load(force: true);
    await vm.next();
    expect(vm.items.length, 24);
    expect(vm.error, isNotNull);
  });
  test('una escritura invalida la página y reemplaza una consulta anterior en curso', () async {
    final repo = Pages();
    final stale = Completer<List<AgriculturalProduct>>();
    final vm = CataloguePagingViewModel(repo, seed: [product(1)]);
    addTearDown(vm.dispose);
    repo.response = (_, _) => stale.future;
    final previous = vm.load(excludedProducer: 'a', force: true);
    MarketplaceRevision.invalidate();
    expect(vm.items, isEmpty);
    repo.response = (_, _) async => [product(2)];
    await vm.load(excludedProducer: 'a');
    stale.complete([product(1)]);
    await previous;
    expect(vm.items.single.id, 'p2');
    expect(vm.hasMore, isFalse);
    MarketplaceRevision.invalidate();
    repo.response = (_, _) async => [product(3)];
    await vm.next();
    expect(vm.items.single.id, 'p3');
    expect(repo.calls.last.$1, 0);
  });

  test('categorias y publicaciones fallan por separado; categorias comparten solicitudes', () async {
    var categoryCalls = 0, productCalls = 0;
    var failCategories = true, failProducts = false;
    final client = SupabaseClient(
      'https://supabase.example',
      'test',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('categorias_agricolas')) {
          categoryCalls++;
          return http.Response(
            failCategories
                ? '{"code":"42501","message":"denied"}'
                : '[{"id_categoria":1,"nombre_categoria":"Frutas"}]',
            failCategories ? 403 : 200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        productCalls++;
        return http.Response(
          failProducts ? '{"code":"42501","message":"denied"}' : '[]',
          failProducts ? 403 : 200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    final repo = ProductsRepository(supabaseService: Service(client)),
        vm = ProductsViewModel(
          productsRepository: ProductsRepository(
            supabaseService: Service(client),
          ),
        );
    addTearDown(vm.dispose);
    await vm.loadCatalogue();
    expect(vm.catalogueStatus, ProductsStatus.ready);
    expect(vm.categoryError, isNotNull);
    failCategories = false;
    failProducts = true;
    await vm.loadCatalogue(force: true);
    expect(vm.catalogueStatus, ProductsStatus.error);
    expect(vm.categories.single.name, 'Frutas');
    final before = categoryCalls;
    await Future.wait([repo.getCategories(), repo.getCategories()]);
    expect(categoryCalls, before + 1);
    await repo.getCategories();
    expect(categoryCalls, before + 1);
    MarketplaceRevision.invalidateReferences();
    await repo.getCategories();
    expect(categoryCalls, before + 2);
    expect(productCalls, 2);
  });
  test(
    'PostgREST filtra antes de paginar y conserva consultas literales',
    () async {
      final client = SupabaseClient(
        'https://supabase.example',
        'test',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('categorias_agricolas')) {
            return http.Response(
              '[{"id_categoria":1,"nombre_categoria":"Frutas"}]',
              200,
              request: request,
            );
          }
          final params = request.url.queryParameters;
          expect(params['offset'], '24');
          expect(params['limit'], '25');
          expect(params['categoria.nombre_categoria'], 'eq.Frutas');
          expect(params['id_productor'], 'neq.own');
          expect(params['select'], contains('categorias_agricolas!inner'));
          expect(params['or'], contains("O'Connor"));
          expect(params['or'], contains('\\_'));
          return http.Response('[]', 200, request: request);
        }),
      );
      addTearDown(client.dispose);
      final repo = ProductsRepository(supabaseService: Service(client));
      await repo.getCataloguePage(
        offset: 24,
        query: "O'Connor_20%",
        category: 'Frutas',
        excludedProducer: 'own',
      );
    },
  );
  test(
    'una categoria lenta no bloquea las publicaciones ni deja carga infinita',
    () async {
      final category = Completer<http.Response>();
      final client = SupabaseClient(
        'https://supabase.example',
        'test',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('categorias_agricolas')) {
            return category.future;
          }
          return http.Response('[]', 200, request: request);
        }),
      );
      addTearDown(client.dispose);
      final vm = ProductsViewModel(
        productsRepository: ProductsRepository(
          supabaseService: Service(client),
        ),
      );
      addTearDown(vm.dispose);
      await vm.loadCatalogue();
      expect(vm.catalogueStatus, ProductsStatus.ready);
      expect(vm.categoriesLoading, true);
      category.complete(
        http.Response(
          '[]',
          200,
          request: http.Request(
            'GET',
            Uri.parse('https://supabase.example/rest/v1/categorias_agricolas'),
          ),
        ),
      );
      await vm.loadCategories();
      expect(vm.categoriesLoading, false);
    },
  );
}
