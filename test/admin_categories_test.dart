import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/constants/app_colors.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/admin/data/repositories/admin_categories_repository.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_categories_service.dart';
import 'package:proyecto_agro/features/admin/presentation/viewmodels/admin_categories_viewmodel.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_categories_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Supabase extends SupabaseService {
  _Supabase(this.testClient);
  final SupabaseClient testClient;
  @override
  SupabaseClient get client => testClient;
}

Map<String, dynamic> _response({bool empty = false}) => {
  'contadores': {'total': 2, 'con_productos': 1, 'sin_productos': 1},
  'categorias': empty
      ? []
      : [
          {'id': 1, 'nombre': 'Frutas', 'productos': 5, 'recomendaciones': 0},
          {'id': 2, 'nombre': 'Granos', 'productos': 0, 'recomendaciones': 1},
        ],
};

class _Service extends AdminCategoriesService {
  _Service() : super(SupabaseService());
  bool fail = false;
  String lastQuery = '';
  final categories = (_response()['categorias'] as List)
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList();
  final writes = <({int? id, String name})>[];
  Completer<void>? pendingSave;
  String? saveError;
  // Registra las eliminaciones y permite simular respuestas pendientes o rechazadas.
  final deletions = <int>[];
  Completer<void>? pendingDelete;
  String? deleteError;

  @override
  Future<void> delete(int id) async {
    deletions.add(id);
    if (deleteError case final code?) {
      throw PostgrestException(message: 'error simulado', code: code);
    }
    await pendingDelete?.future;
    categories.removeWhere((row) => row['id'] == id);
  }

  @override
  Future<Map<String, dynamic>> fetch({required String query}) async {
    lastQuery = query;
    if (fail) throw StateError('error simulado');
    final withProducts = categories.where((row) => row['productos'] > 0).length;
    return {
      'contadores': {
        'total': categories.length,
        'con_productos': withProducts,
        'sin_productos': categories.length - withProducts,
      },
      'categorias': categories
          .where(
            (row) => (row['nombre'] as String).toLowerCase().contains(query),
          )
          .toList(),
    };
  }

  @override
  Future<void> save({int? id, required String name}) async {
    writes.add((id: id, name: name));
    if (saveError case final code?) {
      throw PostgrestException(message: 'error simulado', code: code);
    }
    await pendingSave?.future;
    if (id == null) {
      categories.add({
        'id': categories.length + 1,
        'nombre': name,
        'productos': 0,
        'recomendaciones': 0,
      });
    } else {
      categories.singleWhere((row) => row['id'] == id)['nombre'] = name;
    }
  }
}

class _DelayedService extends AdminCategoriesService {
  _DelayedService() : super(SupabaseService());
  final pending = <String, Completer<Map<String, dynamic>>>{};
  @override
  Future<Map<String, dynamic>> fetch({required String query}) =>
      (pending[query] = Completer<Map<String, dynamic>>()).future;
}

void main() {
  test('envía la búsqueda a la RPC y propaga la denegación simulada', () async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test',
      httpClient: MockClient((request) async {
        expect(request.url.path, endsWith('/rpc/agro_admin_listar_categorias'));
        expect(jsonDecode(request.body), {'p_busqueda': 'fru'});
        return http.Response(
          jsonEncode({'code': '42501', 'message': 'denegado'}),
          403,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    await expectLater(
      AdminCategoriesService(_Supabase(client)).fetch(query: 'fru'),
      throwsA(
        isA<PostgrestException>().having((e) => e.code, 'código', '42501'),
      ),
    );
  });

  test('envía los parámetros de las tres RPC de escritura', () async {
    final requests = <http.Request>[];
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test',
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({'id': 17, 'nombre': 'Raíces'}),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    final service = AdminCategoriesService(_Supabase(client));
    await service.save(name: 'Raíces');
    await service.save(id: 17, name: 'Raíces');
    expect(
      requests.first.url.path,
      endsWith('/rpc/agro_admin_crear_categoria'),
    );
    expect(jsonDecode(requests.first.body), {'p_nombre': 'Raíces'});
    expect(
      requests.last.url.path,
      endsWith('/rpc/agro_admin_editar_categoria'),
    );
    expect(jsonDecode(requests.last.body), {
      'p_id_categoria': 17,
      'p_nombre': 'Raíces',
    });
    await service.delete(17);
    expect(
      requests.last.url.path,
      endsWith('/rpc/agro_admin_eliminar_categoria'),
    );
    expect(jsonDecode(requests.last.body), {'p_id_categoria': 17});
  });

  // Cubre la serialización y los rechazos devueltos por el servidor.
  test('bloquea escrituras simultáneas durante la eliminación', () async {
    final service = _Service()..pendingDelete = Completer<void>();
    final model = AdminCategoriesViewModel(AdminCategoriesRepository(service));
    addTearDown(model.dispose);
    final first = model.delete(3);
    expect(await model.delete(3), 'Ya hay una operación en curso.');
    expect(await model.save(id: 3, name: 'Otro'), isNotNull);
    expect(service.deletions, [3]);
    expect(service.writes, isEmpty);
    service.pendingDelete!.complete();
    expect(await first, isNull);
    for (final entry in {
      '23503': 'No se puede eliminar esta categoría. Está vinculada a publicaciones, recomendaciones o referencias del catálogo agrícola.',
      '42501': 'Tu sesión no tiene permiso para eliminar categorías.',
      'P0002': 'La categoría ya no existe.',
      'XX000': 'No se pudo eliminar la categoría. Intenta de nuevo.',
    }.entries) {
      service.deleteError = entry.key;
      expect(await model.delete(3), entry.value);
      expect(model.saving, isFalse);
    }
  });

  testWidgets('explica dependencias y confirma solo la categoría libre', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(280, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = _Service()
      ..categories.add({
        'id': 3,
        'nombre': 'Hortalizas de temporada',
        'productos': 0,
        'recomendaciones': 0,
        'referencias': 0,
      });
    service.categories.add({
      'id': 4,
      'nombre': 'Catálogo agrícola',
      'productos': 0,
      'recomendaciones': 0,
      'referencias': 1,
    });
    final model = AdminCategoriesViewModel(AdminCategoriesRepository(service));
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(body: AdminCategoriesView(viewModel: model)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder trashFor(String name) => find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Eliminar $name',
    );
    final listScroll = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    for (final entry in {
      'Frutas': 'publicaciones comerciales',
      'Granos': 'recomendaciones',
      'Catálogo agrícola': 'referencias del catálogo agrícola',
    }.entries) {
      final reason = find.text('Eliminación bloqueada por ${entry.value}.');
      await tester.scrollUntilVisible(reason, 180, scrollable: listScroll);
      expect(reason, findsOneWidget);
      expect(trashFor(entry.key), findsNothing);
    }
    expect(service.deletions, isEmpty);
    tester.state<ScrollableState>(listScroll).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hort');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    final trash = trashFor('Hortalizas de temporada');
    await tester.ensureVisible(trash);
    expect(tester.widget<IconButton>(trash).onPressed, isNotNull);
    expect(tester.widget<IconButton>(trash).color, AppColors.error);
    await tester.tap(trash);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(service.deletions, isEmpty);
    await tester.tap(trash);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(service.deletions, [3]);
    expect(service.lastQuery, 'hort');
    expect(find.text('hort'), findsOneWidget);
    expect(find.text('Categoría eliminada.'), findsOneWidget);
    expect(find.text('No se encontraron categorías.'), findsOneWidget);
    expect(model.result!.total, 3);
    expect(model.result!.withProducts, 1);
    expect(model.result!.withoutProducts, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'envía búsquedas al servidor y conserva los nombres con tildes',
    () async {
      final queries = {
        'cafe': 'Café y cacao',
        'café': 'Café y cacao',
        '\t\u00A0CAFE\u2029': 'Café y cacao',
        'tuberculos': 'Tubérculos',
        'TUBERCULOS': 'Tubérculos',
        ' legum ': 'Legumbres',
      };
      final sent = <String>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          expect(
            request.url.path,
            endsWith('/rpc/agro_admin_listar_categorias'),
          );
          final params = jsonDecode(request.body) as Map<String, dynamic>;
          final query = params['p_busqueda'] as String;
          sent.add(query);
          final matching = const {
            'cafe': 'Café y cacao',
            'café': 'Café y cacao',
            'CAFE': 'Café y cacao',
            'tuberculos': 'Tubérculos',
            'TUBERCULOS': 'Tubérculos',
            'legum': 'Legumbres',
          };
          return http.Response(
            jsonEncode({
              'contadores': {
                'total': 3,
                'con_productos': 2,
                'sin_productos': 1,
              },
              'categorias': [
                {
                  'id': 1,
                  'nombre': matching[query]!,
                  'productos': 4,
                  'recomendaciones': 2,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final model = AdminCategoriesViewModel(
        AdminCategoriesRepository(AdminCategoriesService(_Supabase(client))),
      );
      addTearDown(model.dispose);
      for (final entry in queries.entries) {
        await model.search(entry.key);
        final result = model.result!;
        expect(result.categories.single.name, entry.value);
        expect(result.categories.single.products, 4);
        expect(result.categories.single.recommendations, 2);
        expect(result.total, 3);
      }
      expect(sent, [
        'cafe',
        'café',
        'CAFE',
        'tuberculos',
        'TUBERCULOS',
        'legum',
      ]);
    },
  );

  test(
    'valida el nombre y conserva el filtro y los conteos al guardar',
    () async {
      final service = _Service();
      final model = AdminCategoriesViewModel(
        AdminCategoriesRepository(service),
      );
      addTearDown(model.dispose);
      for (final invalid in [
        '',
        '   ',
        '\t\n',
        '\u00A0\u0085\u2003\u2029\u3000',
        'a' * 101,
      ]) {
        expect(await model.save(name: invalid), isNotNull);
      }
      expect(service.writes, isEmpty);
      final name100 = '🌱' * 100;
      expect(AdminCategoriesViewModel.validateName(' $name100 '), isNull);
      expect(
        AdminCategoriesViewModel.validateName('\t\u00A0$name100\u202f\r\n'),
        isNull,
      );
      expect(AdminCategoriesViewModel.validateName('${name100}a'), isNotNull);
      expect(
        AdminCategoriesViewModel.trimOuterWhitespace(
          '\u3000Frutos\u00A0secos\u2028',
        ),
        'Frutos\u00A0secos',
      );
      expect(
        AdminCategoriesViewModel.trimOuterWhitespace('\u200BFrutas\uFEFF'),
        '\u200BFrutas\uFEFF',
      );

      await model.search('frut');
      expect(await model.save(name: '\t\u00A0Frutos secos\u202F\r\n'), isNull);
      expect(service.writes.single, (id: null, name: 'Frutos secos'));
      expect(model.result!.total, 3);
      expect(model.result!.withoutProducts, 2);
      expect(await model.save(id: 1, name: 'Frutas'), isNull);
      expect(await model.save(id: 1, name: ' Frutales '), isNull);
      expect(model.query, 'frut');
      expect(service.lastQuery, 'frut');
      final edited = model.result!.categories.singleWhere((row) => row.id == 1);
      expect(edited.name, 'Frutales');
      expect(edited.products, 5);
      expect(model.result!.withProducts, 1);
    },
  );

  test('rechaza envíos simultáneos e informa los errores de la RPC', () async {
    final service = _Service()..pendingSave = Completer<void>();
    final model = AdminCategoriesViewModel(AdminCategoriesRepository(service));
    addTearDown(model.dispose);
    final first = model.save(name: 'Hortalizas');
    expect(model.saving, isTrue);
    expect(await model.save(name: 'Otra'), 'Ya hay un guardado en curso.');
    expect(service.writes, hasLength(1));
    service.pendingSave!.complete();
    expect(await first, isNull);
    for (final entry in {
      '22023': 'Revisa el nombre de la categoría.',
      '23505': 'Ya existe una categoría con ese nombre.',
      '42501': 'Tu sesión no tiene permiso para guardar categorías.',
      'P0002': 'La categoría ya no existe. Actualiza el listado.',
    }.entries) {
      service.saveError = entry.key;
      expect(await model.save(id: 1, name: 'Granos'), entry.value);
      expect(model.saving, isFalse);
    }
  });

  test(
    'ignora una respuesta anterior que termina después de la búsqueda nueva',
    () async {
      final service = _DelayedService();
      final model = AdminCategoriesViewModel(
        AdminCategoriesRepository(service),
      );
      final first = model.search('primera');
      final second = model.search('segunda');
      service.pending['segunda']!.complete(_response(empty: true));
      await second;
      service.pending['primera']!.complete(_response());
      await first;
      expect(model.result!.categories, isEmpty);
      expect(model.result!.total, 2);
      model.dispose();
    },
  );

  testWidgets(
    'muestra contadores globales, dependencias, búsqueda y reintento en móvil',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = _Service();
      final model = AdminCategoriesViewModel(
        AdminCategoriesRepository(service),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 700),
              textScaler: TextScaler.linear(1.3),
            ),
            child: Scaffold(body: AdminCategoriesView(viewModel: model)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Total: 2'), findsOneWidget);
      expect(find.text('Con productos: 1'), findsOneWidget);
      expect(find.text('Frutas'), findsOneWidget);
      expect(find.text('Publicaciones comerciales: 5'), findsOneWidget);
      expect(find.textContaining('Eliminación bloqueada'), findsWidgets);
      expect(find.byIcon(Icons.lock_outline), findsWidgets);
      expect(find.text('Categorías'), findsNothing);
      await tester.enterText(find.byType(TextField), 'ninguna');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(service.lastQuery, 'ninguna');
      expect(find.text('No se encontraron categorías.'), findsOneWidget);
      expect(find.text('Total: 2'), findsOneWidget);
      service.fail = true;
      await model.load();
      await tester.pumpAndSettle();
      expect(
        find.text('No se pudieron cargar las categorías.'),
        findsOneWidget,
      );
      service.fail = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('No se encontraron categorías.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      model.dispose();
    },
  );

  testWidgets('crea y edita desde formularios en 320 px con texto ampliado', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = _Service();
    final model = AdminCategoriesViewModel(AdminCategoriesRepository(service));
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 700),
            textScaler: TextScaler.linear(1.6),
          ),
          child: Scaffold(body: AdminCategoriesView(viewModel: model)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'frut');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nueva categoría'));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Guardar');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Ingresa un nombre para la categoría.'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), ' Frutos secos ');
    await tester.pumpAndSettle();
    expect(find.text('12/100'), findsOneWidget);
    service.pendingSave = Completer<void>();
    await tester.tap(save);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    service.pendingSave!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Categoría creada.'), findsOneWidget);
    expect(find.text('Total: 3'), findsOneWidget);
    expect(find.text('frut'), findsOneWidget);

    await tester.tap(find.byTooltip('Editar Frutas'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField)).controller!.text,
      'Frutas',
    );
    service.saveError = '23505';
    await tester.enterText(find.byType(TextFormField), ' FRUTOS SECOS ');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      find.text('Ya existe una categoría con ese nombre.'),
      findsOneWidget,
    );

    service.saveError = null;
    await tester.enterText(find.byType(TextFormField), 'Fruta fresca');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Categoría actualizada.'), findsOneWidget);
    expect(find.text('Fruta fresca'), findsOneWidget);
    expect(find.text('Publicaciones comerciales: 5'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
