import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
  @override
  Future<Map<String, dynamic>> fetch({required String query}) async {
    lastQuery = query;
    if (fail) throw StateError('error simulado');
    return _response(empty: query == 'ninguna');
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
      expect(find.text('Productos: 5'), findsOneWidget);
      expect(find.text('Tiene dependencias asociadas.'), findsWidgets);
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
}
