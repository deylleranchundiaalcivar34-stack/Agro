import 'package:proyecto_agro/features/products/data/models/agricultural_category.dart';

// Verifica la edicion con HTTP y seleccion de archivos simulados; no modifica servicios reales.
import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/data/services/product_storage_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_edit_view.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_image_picker.dart';

class EditSupabase extends SupabaseService {
  EditSupabase(this.testClient);
  final SupabaseClient testClient;
  @override
  SupabaseClient get client => testClient;
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
  @override
  User? get currentUser => User.fromJson({
    'id': 'owner',
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'aud': 'authenticated',
    'created_at': '2026-01-01T00:00:00Z',
  });
}

class EditProductsRepository extends ProductsRepository {
  EditProductsRepository(SupabaseService service)
    : super(supabaseService: service);
  @override
  Future<List<AgriculturalCategory>> getCategories() async => const [
    AgriculturalCategory(id: 1, name: 'Hortalizas'),
  ];
}

class EditPickerStorage extends ProductStorageService {
  XFile? selected;
  @override
  Future<XFile?> seleccionarImagen({
    ImageSource source = ImageSource.gallery,
  }) async => selected;
  @override
  Future<String> subirImagen(XFile imagen) =>
      throw StateError('La vista previa no debe subir archivos');
}

// Imagen valida generada en memoria para verificar tambien la decodificacion previa.
Future<XFile> localPhoto() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
      .drawRect(const Rect.fromLTWH(0, 0, 4, 8), Paint()..color = Colors.green);
  final picture = recorder.endRecording();
  final image = await picture.toImage(4, 8);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return XFile.fromData(bytes!.buffer.asUint8List(), name: 'producto.png');
}

void main() {
  testWidgets('cabecera adaptable de 110 px sin desbordar con texto ampliado', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [240.0, 360.0, 900.0]) {
      tester.view.physicalSize = Size(width, 900);
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: ProductImagePicker(
                    productName: 'Tomates de cosecha anunciada',
                    onChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Cambiar fotografia'), findsOneWidget);
        expect(find.byIcon(Icons.eco_outlined), findsOneWidget);
        final preview = find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.constraints?.maxWidth == 110 &&
              w.constraints?.maxHeight == 110,
        );
        expect(tester.getSize(preview), const Size(110, 110));
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
    'selecciona, previsualiza y cancela restaurando la URL anterior sin subir',
    (tester) async {
      final storage = EditPickerStorage();
      storage.selected = await tester.runAsync(localPhoto);
      late Completer<void> selected;
      final changes = <XFile?>[];
      // La portada anterior se resuelve desde memoria: no se abre red ni cache de disco en pruebas.
      final originalImage = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(
          await storage.selected!.readAsBytes(),
        );
        final frame = await codec.getNextFrame();
        codec.dispose();
        return frame.image;
      });
      PaintingBinding.instance.imageCache.putIfAbsent(
        const CachedNetworkImageProvider('https://example.com/old.jpg'),
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: originalImage!)),
        ),
      );
      addTearDown(PaintingBinding.instance.imageCache.clear);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductImagePicker(
              productName: 'Tomates',
              initialImageUrl: 'https://example.com/old.jpg',
              storageService: storage,
              onChanged: (file) {
                changes.add(file);
                if (!selected.isCompleted) selected.complete();
              },
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        selected = Completer<void>();
        await tester.tap(find.text('Cambiar fotografia'));
        await selected.future.timeout(const Duration(seconds: 5));
      });
      await tester.pumpAndSettle();
      expect(changes.single, storage.selected);
      expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
      expect(find.text('Cancelar cambio de fotografia'), findsOneWidget);
      await tester.tap(find.text('Cancelar cambio de fotografia'));
      await tester.pumpAndSettle();
      expect(changes.last, isNull);
      expect(
        tester
            .widget<CachedNetworkImage>(find.byType(CachedNetworkImage))
            .imageUrl,
        'https://example.com/old.jpg',
      );
      expect(find.text('Cancelar cambio de fotografia'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('un archivo invalido conserva la imagen y muestra el error', (
    tester,
  ) async {
    final storage = EditPickerStorage()
      ..selected = XFile.fromData(
        utf8.encode('no es una imagen'),
        name: 'falsa.jpg',
      );
    var changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProductImagePicker(
            productName: 'Tomates',
            storageService: storage,
            onChanged: (_) => changes++,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Cambiar fotografia'));
    await tester.pumpAndSettle();
    expect(changes, 0);
    expect(find.textContaining('Formato no admitido'), findsWidgets);
    expect(find.byIcon(Icons.eco_outlined), findsOneWidget);
  });

  // Montaje real del formulario con Supabase simulado para verificar precarga y PATCH.
  group('formulario de edicion', () {
    late SupabaseClient client;
    late EditSupabase supabase;
    late ProductsViewModel vm;
    late AuthViewModel auth;
    late GoRouter router;
    late List<http.Request> requests;
    late Map<String, dynamic> row;
    late bool inventoryAvailable;
    late bool informationOnly;
    late bool incorporated;
    late bool inventoryError;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      requests = [];
      inventoryAvailable = false;
      informationOnly = false;
      incorporated = false;
      inventoryError = false;
      row = {
        'id_producto': 'product-1',
        'id_productor': 'owner',
        'id_categoria': 1,
        'id_fase_actual': 1,
        'nombre_producto': 'Tomates',
        'cantidad_disponible': 10,
        'unidad_medida': 'kg',
        'precio_unitario': 2,
        'estado_publicacion': true,
        'fecha_estimada_cosecha': '2030-01-15',
        'categoria': {'nombre_categoria': 'Hortalizas'},
        'fase': {'nombre_fase': 'Preventa'},
        'fotografias_producto': <Object>[],
      };
      client = SupabaseClient(
        'https://example.supabase.co',
        'fake-key',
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
          if (r.url.path.endsWith('/categorias_agricolas')) {
            return http.Response(
              '[{"id_categoria":1,"nombre_categoria":"Hortalizas"}]',
              200,
              request: r,
            );
          }
          if (r.url.path.endsWith('/rpc/agro_consultar_inventario')) {
            return http.Response(
              jsonEncode(
                inventoryError
                    ? {'code': '42501', 'message': 'Sin acceso'}
                    : {
                        'id_producto': 'product-1',
                        'unidad_medida': 'kg',
                        'incorporado': incorporated,
                        'cantidad_disponible': row['cantidad_disponible'],
                      },
              ),
              inventoryError ? 403 : 200,
              request: r,
            );
          }
          if (r.method == 'PATCH') {
            row.addAll(jsonDecode(r.body) as Map<String, dynamic>);
          }
          return http.Response(
            jsonEncode(
              r.url.queryParameters.containsKey('id_producto') ? row : [row],
            ),
            200,
            request: r,
          );
        }),
      );
      supabase = EditSupabase(client);
      vm = ProductsViewModel(
        productsRepository: EditProductsRepository(supabase),
      );
      auth = AuthViewModel(
        supabaseService: supabase,
        profileRepository: ProfileRepository(supabaseService: supabase),
      );
      await auth.initialLoad;
      router = GoRouter(
        initialLocation: '/products/product-1/edit',
        routes: [
          GoRoute(
            path: '/products/:id',
            builder: (_, _) =>
                const Scaffold(body: Text('Detalle actualizado')),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, _) => ProductEditView(
                  productId: 'product-1',
                  inventoryAvailable: inventoryAvailable,
                  informationOnly: informationOnly,
                ),
              ),
            ],
          ),
        ],
      );
    });
    tearDown(() async {
      router.dispose();
      auth.dispose();
      vm.dispose();
      await client.dispose();
    });
    Future<void> open(WidgetTester tester) async {
      await tester.runAsync(() => vm.loadCategories());
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthViewModel>.value(value: auth),
            ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('solo una consulta confirmada habilita la edición heredada', (
      tester,
    ) async {
      inventoryAvailable = true;
      await open(tester);
      expect(
        find.text('Cantidad y unidad se gestionan desde Inventario.'),
        findsNothing,
      );
      expect(
        requests.any(
          (r) => r.url.path.endsWith('/rpc/agro_consultar_inventario'),
        ),
        isTrue,
      );
    });

    testWidgets(
      'HAB-03.2 editar información conserva el saldo y la visibilidad',
      (tester) async {
        informationOnly = true;
        row['fase'] = {'nombre_fase': 'Venta directa'};
        row['cantidad_disponible'] = 0;
        await open(tester);
        expect(find.text('Gestionar publicación'), findsNothing);
        expect(find.text('Ocultar producto'), findsNothing);
        expect(find.text('Eliminar definitivamente'), findsNothing);
        await tester.tap(find.text('Guardar cambios'));
        await tester.pumpAndSettle();
        final patch = requests.singleWhere(
          (request) => request.method == 'PATCH',
        );
        final sent = jsonDecode(patch.body) as Map<String, dynamic>;
        expect(sent.containsKey('cantidad_disponible'), isFalse);
        expect(sent.containsKey('unidad_medida'), isFalse);
        expect(sent.containsKey('estado_publicacion'), isFalse);
      },
    );

    testWidgets('el saldo incorporado se protege con la bandera apagada', (
      tester,
    ) async {
      row['fase'] = {'nombre_fase': 'Venta directa'};
      incorporated = true;
      row['cantidad_disponible'] = 0;
      await open(tester);
      expect(
        requests.any(
          (r) => r.url.path.endsWith('/rpc/agro_consultar_inventario'),
        ),
        isTrue,
      );
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();
      final patch = requests.singleWhere(
        (request) => request.method == 'PATCH',
      );
      final sent = jsonDecode(patch.body) as Map<String, dynamic>;
      expect(sent.containsKey('cantidad_disponible'), isFalse);
      expect(sent.containsKey('unidad_medida'), isFalse);
    });

    for (final failed in [false, true]) {
      testWidgets(
        'el formulario protege stock cero con consulta fallida=$failed',
        (tester) async {
          inventoryAvailable = true;
          incorporated = true;
          inventoryError = failed;
          row['cantidad_disponible'] = 0;
          await open(tester);
          await tester.tap(find.text('Guardar cambios'));
          await tester.pumpAndSettle();
          final patch = requests.singleWhere(
            (request) => request.method == 'PATCH',
          );
          final sent = jsonDecode(patch.body) as Map<String, dynamic>;
          expect(sent.containsKey('cantidad_disponible'), isFalse);
          expect(sent.containsKey('unidad_medida'), isFalse);
          expect(find.text('Detalle actualizado'), findsOneWidget);
        },
      );
    }

    testWidgets(
      'precarga, guarda el mismo ID, quita fecha y conserva la fotografia',
      (tester) async {
        await open(tester);
        expect(find.text('Cambiar fotografia'), findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .controller!
              .text,
          'Tomates',
        );
        expect(
          tester.getBottomRight(find.text('Guardar cambios')).dy,
          lessThan(600),
        );
        await tester.enterText(
          find.byType(TextFormField).first,
          'Tomates editados',
        );
        await tester.ensureVisible(find.text('Quitar fecha de cosecha'));
        await tester.tap(find.text('Quitar fecha de cosecha'));
        await tester.pump();
        await tester.tap(find.text('Guardar cambios'));
        await tester.pumpAndSettle();
        final write = requests.singleWhere((r) => r.method == 'PATCH');
        expect(write.url.queryParameters['id_producto'], 'eq.product-1');
        expect(row['nombre_producto'], 'Tomates editados');
        expect(row['fecha_estimada_cosecha'], isNull);
        expect(row['id_fase_actual'], 1);
        expect(
          requests.any((r) => r.method == 'POST' || r.method == 'DELETE'),
          isFalse,
        );
        expect(
          find.text('Publicacion actualizada correctamente'),
          findsOneWidget,
        );
        expect(find.text('Detalle actualizado'), findsOneWidget);
      },
    );

    testWidgets('cancelar regresa sin escrituras', (tester) async {
      await open(tester);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(requests.every((r) => r.method == 'GET'), isTrue);
      expect(find.text('Detalle actualizado'), findsOneWidget);
    });

    testWidgets('acciones de edicion quedan visibles con teclado abierto', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await open(tester);
      await tester.tap(find.byType(TextFormField).first);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();

      expect(find.byType(AnimatedPadding), findsNothing);
      expect(find.text('Guardar cambios'), findsOneWidget);
      expect(find.text('Cancelar'), findsOneWidget);
      expect(
        tester.getRect(find.text('Guardar cambios')).bottom,
        lessThan(440),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('un producto ajeno no abre los campos editables', (
      tester,
    ) async {
      row['id_productor'] = 'other';
      await open(tester);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Guardar cambios'), findsNothing);
      expect(requests.every((r) => r.method == 'GET'), isTrue);
    });

    testWidgets('errores de nombre, cantidad y precio bloquean escrituras', (
      tester,
    ) async {
      await open(tester);
      await tester.enterText(find.byType(TextFormField).at(0), '');
      await tester.ensureVisible(find.byType(TextFormField).at(2));
      await tester.enterText(find.byType(TextFormField).at(2), '0');
      await tester.ensureVisible(find.byType(TextFormField).at(3));
      await tester.enterText(find.byType(TextFormField).at(3), '-1');
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();
      expect(requests.every((r) => r.method == 'GET'), isTrue);
      expect(find.text('Ingresa un precio valido.'), findsOneWidget);
      expect(find.text('Guardar cambios'), findsOneWidget);
    });
  });
}
