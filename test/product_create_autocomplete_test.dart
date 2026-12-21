import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'dart:convert';

import 'package:image_picker/image_picker.dart';
import 'package:proyecto_agro/core/services/agro_vision_service.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/widgets/agro_select_field.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_category.dart';
import 'package:proyecto_agro/features/products/data/models/product_name_suggestion.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/models/product_initial_phase.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_image_picker.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_create_view.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_name_field.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'product_delete_test.dart' show DeleteTestSupabase;

class _FormVision extends AgroVisionService {
  final requests = <Completer<List<AgroProductoDetectado>>>[];
  @override
  Future<List<AgroProductoDetectado>> detectarProductoDesdeXFile(XFile image) {
    final request = Completer<List<AgroProductoDetectado>>();
    requests.add(request);
    return request.future;
  }

  @override
  Future<bool> hasConnection() async => false;
}

class _ProductNameRepository extends ProductsRepository {
  _ProductNameRepository(SupabaseService supabase, this.search)
    : super(supabaseService: supabase);

  final ProductNameSearch search;

  @override
  Future<List<ProductNameSuggestion>> searchProductNames(String query) =>
      search(query);
}

void main() {
  late SupabaseClient client;
  Map<String, dynamic>? publication;
  bool online = true;
  bool connectionThrows = false;
  final queries = <String>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    publication = null;
    online = true;
    connectionThrows = false;
    queries.clear();
    client = SupabaseClient(
      'https://example.supabase.co',
      'test',
      httpClient: MockClient((request) async {
        final endpoint = request.url.pathSegments.last;
        final Object response;
        if (endpoint == 'agro_buscar_productos_referencia') {
          final term =
              (jsonDecode(request.body) as Map<String, dynamic>)['p_busqueda']
                  as String;
          queries.add(term);
          if (term == 'cosecha familiar de ensayo') {
            throw http.ClientException('Conexión no disponible');
          }
          response = switch (term) {
            'mora' => [
              {
                'nombre': 'Mora',
                'id_categoria': 18,
                'nombre_categoria': 'Frutas',
              },
            ],
            'palta' => [
              {
                'nombre': 'Aguacate',
                'id_categoria': 18,
                'nombre_categoria': 'Frutas',
              },
            ],
            _ => <Object>[],
          };
        } else if (endpoint == 'usuarios') {
          response = {
            'id_usuario': 'owner',
            'tipos_usuario': {'nombre_tipo': 'producer'},
          };
        } else if (endpoint == 'categorias_agricolas') {
          response = [
            {'id_categoria': 18, 'nombre_categoria': 'Frutas'},
            {'id_categoria': 52, 'nombre_categoria': 'Tuberculos'},
          ];
        } else if (endpoint == 'fases_comercializacion') {
          response = {'id_fase': 31};
        } else if (endpoint == 'productos' && request.method == 'POST') {
          publication = jsonDecode(request.body) as Map<String, dynamic>;
          response = {'id_producto': 'p1'};
        } else {
          response = <Object>[];
        }
        return http.Response(jsonEncode(response), 200, request: request);
      }),
    );
  });
  tearDown(() => client.dispose());

  testWidgets('ignora una respuesta que llega después de la búsqueda nueva', (
    tester,
  ) async {
    const frutas = AgriculturalCategory(id: 18, name: 'Frutas');
    const aguacate = ProductNameSuggestion(name: 'Aguacate', category: frutas);
    const mora = ProductNameSuggestion(name: 'Mora', category: frutas);
    final slow = Completer<List<ProductNameSuggestion>>();
    final requested = <String>[];
    final products = ProductsViewModel(
      productsRepository: _ProductNameRepository(DeleteTestSupabase(client), (
        query,
      ) async {
        requested.add(query);
        return query == 'mora' ? slow.future : const [aguacate];
      }),
    );
    addTearDown(products.dispose);

    List<ProductNameSuggestion>? previous;
    List<ProductNameSuggestion>? latest;
    unawaited(
      products.searchProductNames('mora').then((value) => previous = value),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(requested, ['mora']);

    unawaited(
      products.searchProductNames('palta').then((value) => latest = value),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(previous, isEmpty);
    expect(latest, [aguacate]);

    slow.complete(const [mora]);
    await tester.pump();
    expect(latest, [aguacate]);
    expect((await products.searchProductNames(' PÁLTA ')).single, aguacate);

    unawaited(products.searchProductNames('mora'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(requested, ['mora', 'palta', 'mora']);
  });

  testWidgets(
    'una respuesta antigua no resuelve la categoría ni termina la carga actual',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final mora = Completer<List<ProductNameSuggestion>>();
      final papa = Completer<List<ProductNameSuggestion>>();
      var searching = false;
      int? category;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductNameField(
              controller: controller,
              enabled: true,
              search: (query) => query == 'mora' ? mora.future : papa.future,
              onSearchingChanged: (value) => searching = value,
              onNameChanged: () => category = null,
              onCategoryResolved: (value) => category = value,
            ),
          ),
        ),
      );
      final field = find.byType(TextFormField);
      await tester.enterText(field, 'mora');
      await tester.pump();
      await tester.enterText(field, 'papa');
      await tester.pump();
      mora.complete(const [
        ProductNameSuggestion(
          name: 'Mora',
          category: AgriculturalCategory(id: 18, name: 'Frutas'),
        ),
      ]);
      await tester.pump();
      expect(searching, isTrue);
      expect(category, isNull);
      papa.completeError(Exception('Sin conexión'));
      await tester.pumpAndSettle();
      expect(searching, isFalse);
      expect(category, isNull);
      expect(
        find.text(
          'Sin conexión al catálogo. Puedes registrar el producto manualmente.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('sugiere nombre y categoría y admite publicar un nombre manual', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final supabase = DeleteTestSupabase(client);
    final auth = AuthViewModel(
      supabaseService: supabase,
      profileRepository: ProfileRepository(supabaseService: supabase),
    );
    final products = ProductsViewModel(
      productsRepository: ProductsRepository(supabaseService: supabase),
    );
    final vision = _FormVision();
    final router = GoRouter(
      // Servicios sintéticos: ninguna fotografía ni publicación sale del test.
      initialLocation: AppRoutes.productCreate,
      routes: [
        GoRoute(
          path: AppRoutes.productCreate,
          builder: (_, _) => ProductCreateView(
            visionService: vision,
            connectionCheck: () async {
              if (connectionThrows) throw StateError('Conexión interrumpida');
              return online;
            },
          ),
        ),
        GoRoute(
          path: AppRoutes.products,
          builder: (_, _) => const Scaffold(body: Text('Publicación recibida')),
        ),
      ],
    );
    addTearDown(auth.dispose);
    addTearDown(products.dispose);
    addTearDown(router.dispose);

    await tester.runAsync(() => auth.initialLoad);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: products),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    final name = find.widgetWithText(TextFormField, 'Nombre del producto');
    final category = find.byType(AgroSelectField<int>);
    expect(
      tester
          .widget<AgroSelectField<ProductInitialPhase>>(
            find.byType(AgroSelectField<ProductInitialPhase>),
          )
          .initialValue,
      ProductInitialPhase.directSale,
    );
    expect(
      tester.getTopLeft(find.byType(ProductImagePicker)).dy,
      lessThan(tester.getTopLeft(name).dy),
    );
    final publishAction = find.widgetWithText(
      FilledButton,
      'Publicar producto',
    );
    void photo(String? path) => tester
        .widget<ProductImagePicker>(find.byType(ProductImagePicker))
        .onChanged(path == null ? null : XFile(path));
    photo('borrosa.jpg');
    await tester.pump();
    expect(tester.widget<FilledButton>(publishAction).onPressed, isNull);
    vision.requests.last.complete([]);
    await tester.pumpAndSettle();
    expect(find.textContaining('No identificamos el producto'), findsOneWidget);
    expect(tester.widget<FilledButton>(publishAction).onPressed, isNotNull);
    photo('sin_conexion.jpg');
    vision.requests.last.completeError(
      const AgroVisionException('Sin conexión', offline: true),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(publishAction).onPressed, isNotNull);
    photo(null);
    await tester.pumpAndSettle();
    expect(publishAction.hitTestable(), findsOneWidget);
    addTearDown(tester.view.resetViewInsets);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pumpAndSettle();
    expect(publishAction.hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(publishAction).dy, lessThanOrEqualTo(400));
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await tester.tap(publishAction);
    await tester.pumpAndSettle();
    expect(publication, isNull);
    expect(tester.takeException(), isNull);
    await tester.enterText(name, 'Mora');
    await tester.pump(const Duration(milliseconds: 399));
    expect(find.text('Buscando en el catálogo agrícola…'), findsOneWidget);
    expect(tester.widget<AgroSelectField<int>>(category).enabled, isFalse);
    expect(queries, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(queries, ['mora']);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('¿Descartar cambios?'), findsOneWidget);
    await tester.tap(find.text('Seguir editando'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(name).controller!.text, 'Mora');
    expect(
      find.descendant(of: category, matching: find.text('Frutas')),
      findsOneWidget,
    );
    expect(tester.widget<AgroSelectField<int>>(category).enabled, isFalse);
    queries.clear();
    await tester.enterText(name, 'pa');
    await tester.pump(const Duration(milliseconds: 450));
    expect(queries, isEmpty);
    expect(tester.widget<AgroSelectField<int>>(category).enabled, isFalse);
    expect(
      find.descendant(of: category, matching: find.text('Frutas')),
      findsNothing,
    );
    await tester.enterText(name, ' PÁLTA ');
    await tester.pump(const Duration(milliseconds: 399));
    expect(queries, isEmpty);
    expect(find.text('Aguacate'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(queries, ['palta']);
    await tester.enterText(name, 'zzkxwy');
    await tester.pump();
    expect(find.text('Aguacate'), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(queries, ['palta', 'zzkxwy']);
    await tester.enterText(name, 'palta');
    await tester.pumpAndSettle();
    expect(queries, ['palta', 'zzkxwy']);
    await tester.tap(find.text('Aguacate'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(name).controller!.text, 'Aguacate');
    expect(
      find.descendant(of: category, matching: find.text('Frutas')),
      findsOneWidget,
    );

    expect(
      tester
          .widget<TextField>(
            find.descendant(of: name, matching: find.byType(TextField)),
          )
          .readOnly,
      isTrue,
    );
    await tester.tap(find.text('Corregir producto'));
    await tester.pumpAndSettle();
    await tester.enterText(name, 'Cosecha familiar de ensayo');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Aguacate'), findsNothing);
    expect(queries.last, 'cosecha familiar de ensayo');
    expect(tester.widget<AgroSelectField<int>>(category).enabled, isFalse);
    await tester.ensureVisible(find.text('Mi producto no está en el catálogo'));
    await tester.tap(find.text('Mi producto no está en el catálogo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AgroSelectField<int>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tuberculos').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar producto'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(
            find.descendant(of: name, matching: find.byType(TextField)),
          )
          .readOnly,
      isTrue,
    );

    final quantity = find.widgetWithText(TextFormField, 'Cantidad disponible');
    photo('mora.jpg');
    vision.requests.last.complete([
      const AgroProductoDetectado(
        nombreEspanol: 'Mora',
        etiquetaOriginal: 'Mora',
        confianza: .95,
        serverValidated: true,
      ),
    ]);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('La foto sugiere otro producto'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Conservar selección'));
    await tester.tap(find.text('Conservar selección'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextFormField>(name).controller!.text,
      'Cosecha familiar de ensayo',
    );
    expect(tester.widget<AgroSelectField<int>>(category).initialValue, 52);
    photo(null);
    await tester.pumpAndSettle();
    final unit = find.byType(AgroSelectField<ProductUnit>);
    final price = find.widgetWithText(TextFormField, 'Precio por kg (USD)');
    final submit = find.widgetWithText(FilledButton, 'Publicar producto');
    Future<void> scrollTo(Finder target) => tester.scrollUntilVisible(
      target,
      220,
      scrollable: find.byType(Scrollable).first,
    );

    await scrollTo(quantity);
    await tester.enterText(quantity, '5');
    await scrollTo(unit);
    await tester.tap(unit);
    await tester.pumpAndSettle();
    await tester.tap(find.text(ProductUnit.kg.label).last);
    await tester.pumpAndSettle();
    await scrollTo(price);
    await tester.enterText(price, '2');
    final phase = find.byType(AgroSelectField<ProductInitialPhase>);
    Future<void> selectPhase(String label) async {
      await scrollTo(phase);
      await tester.tap(phase);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await selectPhase('Preventa');
    tester.state<FormState>(find.byType(Form).first).validate();
    await tester.pumpAndSettle();
    expect(find.text('Selecciona la fecha estimada de disponibilidad.'), findsOneWidget);
    final calendar = find.text('Fecha estimada de disponibilidad');
    await scrollTo(calendar);
    await tester.tap(calendar);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    final picker = tester.widget<DatePickerDialog>(
      find.byType(DatePickerDialog),
    );
    expect(picker.lastDate.difference(picker.firstDate).inDays, 15);
    Navigator.of(tester.element(find.byType(DatePickerDialog))).pop();
    await tester.pumpAndSettle();
    expect(calendar, findsOneWidget);
    await tester.tap(calendar);
    await tester.pumpAndSettle();
    final date = DateUtils.dateOnly(DateTime.now())
        .add(const Duration(days: 2));
    Navigator.of(tester.element(find.byType(DatePickerDialog))).pop(date);
    await tester.pumpAndSettle();
    expect(find.text('Selecciona la fecha estimada de disponibilidad.'), findsNothing);
    expect(find.textContaining('Cosecha estimada:'), findsOneWidget);
    await selectPhase('Venta directa');
    await selectPhase('Preventa');
    expect(find.textContaining('Cosecha estimada:'), findsOneWidget);
    expect(tester.widget<TextFormField>(quantity).controller!.text, '5');
    expect(tester.widget<TextFormField>(price).controller!.text, '2');
    await selectPhase('Venta directa');
    await scrollTo(submit);
    online = false;
    connectionThrows = true;
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(publication, isNull);
    expect(
      find.text(
        'Sin conexión. Conservamos tus datos; vuelve a intentar publicar cuando tengas internet.',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    online = true;
    connectionThrows = false;
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(publication?['nombre_producto'], 'Cosecha familiar de ensayo');
    expect(publication?['id_categoria'], 52);
    expect(find.text('Publicación recibida'), findsOneWidget);
  });
}
