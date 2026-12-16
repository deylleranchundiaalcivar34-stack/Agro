import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/widgets/agro_select_field.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_catalog_reference.dart';
import 'package:proyecto_agro/features/admin/data/repositories/admin_categories_repository.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_catalog_service.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_categories_service.dart';
import 'package:proyecto_agro/features/admin/presentation/viewmodels/admin_categories_viewmodel.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_catalog_view.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_reference_editor.dart';

class _Supabase extends SupabaseService {
  _Supabase(this.client);

  @override
  final SupabaseClient client;
}

class _Categories extends AdminCategoriesService {
  _Categories({this.references}) : super(SupabaseService());

  final int? references;
  int requests = 0;
  final deletions = <int>[];

  @override
  Future<Map<String, dynamic>> fetch({required String query}) async {
    requests++;
    return {
      'contadores': {'total': 1, 'con_productos': 0, 'sin_productos': 1},
      'categorias': [
        {
          'id': 1,
          'nombre': 'Frutas',
          'productos': 0,
          'recomendaciones': 0,
          'referencias': ?references,
        },
      ],
    };
  }

  @override
  Future<void> delete(int id) async => deletions.add(id);
}

class _Catalog extends AdminCatalogService {
  _Catalog({this.unavailable = false}) : super(SupabaseService());

  final bool unavailable;
  int requests = 0;
  AdminCatalogReference? saved;
  ({int? category, ReferenceStatus? status, bool descending})? selectedFilters;

  @override
  Future<AdminCatalogPage> fetch({
    required String query,
    int? categoryId,
    ReferenceStatus? status,
    required bool descending,
    required int offset,
  }) async {
    requests++;
    selectedFilters = (
      category: categoryId,
      status: status,
      descending: descending,
    );
    if (unavailable) {
      throw const PostgrestException(
        code: 'PGRST202',
        message: 'Missing function',
      );
    }
    return const AdminCatalogPage(
      total: 1,
      categories: {1: 'Frutas', 2: 'Verduras'},
      references: [
        AdminCatalogReference(
          id: 12,
          version: '42',
          name: 'Uvilla',
          categoryId: 1,
          variety: 'Andina',
          scientificName: 'Physalis peruviana',
          source: CatalogSource(
            name: 'Agro+',
            url: 'https://example.com/uvilla',
          ),
          status: ReferenceStatus.approved,
          aliases: [
            CatalogAlias(
              name: 'Uchuva',
              source: CatalogSource(
                name: 'Ficha',
                originalName: 'Uchuva andina',
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Future<void> save(AdminCatalogReference reference) async {
    saved = reference;
  }
}

Future<void> _mount(
  WidgetTester tester,
  _Categories categories, [
  _Catalog? catalog,
]) async {
  final model = AdminCategoriesViewModel(AdminCategoriesRepository(categories));
  addTearDown(model.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: AdminCatalogView(
          categoriesViewModel: model,
          catalogService: catalog,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'las categorías conservan sus datos si las referencias no están disponibles',
    (tester) async {
      final categories = _Categories();
      final catalog = _Catalog(unavailable: true);
      await _mount(tester, categories, catalog);
      expect(find.text('Frutas'), findsOneWidget);
      expect(find.text('Conteo de referencias no disponible'), findsOneWidget);
      expect(find.byTooltip('Eliminar Frutas'), findsNothing);
      expect(categories.requests, 1);
      expect(catalog.requests, 0);

      await tester.tap(find.text('Referencias'));
      await tester.pumpAndSettle();
      expect(
        find.text('La gestión de referencias aún no está disponible.'),
        findsOneWidget,
      );
      expect(find.text('Reintentar'), findsOneWidget);
      expect(find.text('Nueva referencia'), findsNothing);
      expect(catalog.requests, 1);

      await tester.tap(find.text('Categorías'));
      await tester.pumpAndSettle();
      expect(find.text('Frutas'), findsOneWidget);
    },
  );

  testWidgets('aplica y limpia filtros sin perder el orden de referencias', (
    tester,
  ) async {
    final catalog = _Catalog();
    await _mount(tester, _Categories(), catalog);
    await tester.tap(find.text('Referencias'));
    await tester.pumpAndSettle();

    final category = find.byType(AgroSelectField<int>);
    final status = find.byType(AgroSelectField<ReferenceStatus>);
    final order = find.byType(AgroSelectField<bool>);
    await _choose(tester, category, 'Verduras');
    await _choose(tester, status, 'Rechazada');
    await _choose(tester, order, 'Nombre Z a A');
    expect(catalog.selectedFilters, (
      category: 2,
      status: ReferenceStatus.rejected,
      descending: true,
    ));

    await _choose(tester, category, 'Todas las categorías');
    await _choose(tester, status, 'Todos los estados');
    expect(catalog.selectedFilters, (
      category: null,
      status: null,
      descending: true,
    ));
  });

  testWidgets('requiere una categoría real para crear la referencia', (
    tester,
  ) async {
    final catalog = _Catalog();
    await _mount(tester, _Categories(), catalog);
    await tester.tap(find.text('Referencias'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nueva referencia'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(find.text('Selecciona una categoría.'), findsOneWidget);
    expect(catalog.saved, isNull);
  });

  testWidgets('explica el bloqueo de categoría ligada solo a referencias', (
    tester,
  ) async {
    final categories = _Categories(references: 2);
    await _mount(tester, categories);
    expect(find.text('Referencias del catálogo: 2'), findsOneWidget);
    expect(find.byTooltip('Eliminar Frutas'), findsNothing);
    expect(
      find.text('Eliminación bloqueada por referencias del catálogo agrícola.'),
      findsOneWidget,
    );
    expect(categories.deletions, isEmpty);
  });

  testWidgets(
    'edita una referencia y retira su sinónimo en una pantalla angosta',
    (tester) async {
      tester.view.physicalSize = const Size(320, 750);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final categories = _Categories(references: 1);
      final catalog = _Catalog();
      await _mount(tester, categories, catalog);
      await tester.tap(find.text('Referencias'));
      await tester.pumpAndSettle();
      final reference = find.text('Uvilla');
      await tester.ensureVisible(reference);
      await tester.pumpAndSettle();
      await tester.tap(reference);
      await tester.pumpAndSettle();
      expect(find.text('Uchuva · Ficha'), findsOneWidget);
      final edit = find.text('Editar referencia');
      await tester.ensureVisible(edit);
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();
      final editor = find.byType(AdminReferenceEditor);
      await _choose(
        tester,
        find.descendant(
          of: editor,
          matching: find.byType(AgroSelectField<int>),
        ),
        'Verduras',
      );
      await _choose(
        tester,
        find.descendant(
          of: editor,
          matching: find.byType(AgroSelectField<ReferenceStatus>),
        ),
        'Pendiente',
      );
      final removeAlias = find.byTooltip('Retirar sinónimo');
      await tester.ensureVisible(removeAlias);
      await tester.pumpAndSettle();
      await tester.tap(removeAlias);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(catalog.saved?.id, 12);
      expect(catalog.saved?.version, '42');
      expect(catalog.saved?.categoryId, 2);
      expect(catalog.saved?.status, ReferenceStatus.pending);
      expect(catalog.saved?.aliases, isEmpty);
      expect(catalog.saved?.source.url, 'https://example.com/uvilla');
      expect(find.text('Referencia actualizada.'), findsOneWidget);
      expect(categories.requests, 2);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'envía filtros, página y datos de procedencia por las RPC administrativas',
    () async {
      final requests = <Map<String, dynamic>>[];
      final functions = <String>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          functions.add(request.url.pathSegments.last);
          requests.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            functions.last == 'agro_admin_listar_referencias'
                ? '{"total":0,"categorias":[],"referencias":[]}'
                : '12',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final catalog = AdminCatalogService(_Supabase(client));
      await catalog.fetch(
        query: 'Uchuva',
        categoryId: 1,
        status: ReferenceStatus.rejected,
        descending: true,
        offset: 25,
      );
      await catalog.save(
        const AdminCatalogReference(
          id: 12,
          version: '42',
          name: 'Uvilla',
          categoryId: 1,
          status: ReferenceStatus.pending,
          source: CatalogSource(name: 'Agro+'),
          aliases: [
            CatalogAlias(
              name: 'Uchuva',
              source: CatalogSource(
                name: 'Ficha',
                url: 'https://example.com/ficha',
              ),
            ),
          ],
        ),
      );

      expect(functions, [
        'agro_admin_listar_referencias',
        'agro_admin_guardar_referencia',
      ]);
      expect(requests.first, {
        'p_busqueda': 'Uchuva',
        'p_id_categoria': 1,
        'p_estado': 'rechazado',
        'p_descendente': true,
        'p_desplazamiento': 25,
      });
      expect(requests.last['p_id_referencia'], 12);
      expect(requests.last['p_version'], '42');
      final reference = requests.last['p_referencia'] as Map<String, dynamic>;
      expect(reference['estado'], 'pendiente');
      expect(reference['alias'], [
        {
          'nombre': 'Uchuva',
          'fuente': 'Ficha',
          'fuente_url': 'https://example.com/ficha',
          'nombre_en_fuente': null,
        },
      ]);
    },
  );
}

Future<void> _choose(WidgetTester tester, Finder field, String label) async {
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.pumpAndSettle();
  final option = find.widgetWithText(ListTile, label);
  await tester.ensureVisible(option);
  await tester.pumpAndSettle();
  await tester.tap(option);
  await tester.pumpAndSettle();
}
