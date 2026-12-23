import 'map_panel_test_helpers.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/agro_map_panel.dart';

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/behavior/device_features.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/widgets/agro_brand_loading.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/map/data/models/public_producer_location.dart';
import 'package:proyecto_agro/features/map/data/repositories/public_location_repository.dart';
import 'package:proyecto_agro/features/map/presentation/views/map_view.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _EmptyLocations extends PublicLocationRepository {
  _EmptyLocations([this.pending]) : super(supabaseService: SupabaseService());
  final Future<List<PublicProducerLocation>>? pending;

  @override
  Future<List<PublicProducerLocation>> listPublished() =>
      pending ?? Future.value([]);
}

class _TestProducts extends ProductsRepository {
  _TestProducts([this.published = const []])
    : super(supabaseService: SupabaseService());

  final List<AgriculturalProduct> published;

  @override
  Future<List<AgriculturalProduct>> getPublishedProductsForProducers(
    Iterable<String> producerIds,
  ) async => published
      .where((product) => producerIds.contains(product.producerId))
      .toList();
}

class _NoSession extends SupabaseService {
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  User? get currentUser => null;
}

class _TestLocation extends GeolocatorPlatform {
  _TestLocation(this.permission, {this.pending});

  final LocationPermission permission;
  final Completer<Position>? pending;
  int reads = 0;
  int checks = 0;
  int requests = 0;
  final readAccuracies = <LocationAccuracy?>[];

  @override
  Future<LocationPermission> checkPermission() async {
    checks++;
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    return permission;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    reads++;
    readAccuracies.add(locationSettings?.accuracy);
    if (pending != null) return pending!.future;
    return Position(
      latitude: -1.67,
      longitude: -78.65,
      timestamp: DateTime.utc(2026, 12, 4),
      accuracy: 10,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}

class _ControlledTiles extends TileProvider {
  final pending = <TileCoordinates, Completer<ImageInfo>>{};

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _ControlledImage(pending[coordinates] = Completer<ImageInfo>());
}

class _ControlledImage extends ImageProvider<_ControlledImage> {
  const _ControlledImage(this.image);

  final Completer<ImageInfo> image;

  @override
  Future<_ControlledImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _ControlledImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(key.image.future);
}

ImageInfo _tileImage() {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(Colors.green, BlendMode.src);
  final picture = recorder.endRecording();
  final image = picture.toImageSync(1, 1);
  picture.dispose();
  return ImageInfo(image: image);
}

void main() {
  const zone = PublicProducerLocation(
    producerId: 'p1',
    alias: 'Finca Norte',
    placeName: 'Guano',
    latitude: -1.67,
    longitude: -78.65,
  );
  AgriculturalProduct product(String producerId, {double quantity = 8}) =>
      AgriculturalProduct(
        id: 'product-1',
        producerId: producerId,
        categoryId: 1,
        phaseId: 1,
        name: 'Tomate',
        availableQuantity: quantity,
        unitPrice: 2,
        isPublished: true,
        categoryName: 'Hortalizas',
        phaseName: 'Preventa',
      );

  testWidgets('productor abre expandido, desplaza productos y se cierra al tocar fuera', (tester) async {
    final auth = AuthViewModel(supabaseService: _NoSession(),
      profileRepository: ProfileRepository(supabaseService: _NoSession()))..setRole(UserRole.buyer);
    addTearDown(auth.dispose);
    final rows = List.generate(16, (i) => AgriculturalProduct(
      id: 'product-$i', producerId: 'p1', categoryId: 1, phaseId: 1,
      name: 'Producto $i', availableQuantity: 2, unitPrice: 1,
      isPublished: true, categoryName: 'Frutas', phaseName: 'Venta directa'));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: auth,
      child: MaterialApp(home: MapView(showTiles: false,
        locationRepository: _EmptyLocations(Future.value([zone])),
        productsRepository: _TestProducts(rows)))));
    await tester.pumpAndSettle();
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
    final center = map.camera.center, zoom = map.camera.zoom;
    await tester.tap(find.byTooltip('Finca Norte · 16 productos'));
    await tester.pumpAndSettle();
    final panelFinder = find.byType(AgroMapPanel).last;
    final panel = tester.widget<AgroMapPanel>(panelFinder);
    expect(panel.controller.size, greaterThan(.4));
    expect(find.text('Productos disponibles').hitTestable(), findsOneWidget);
    final scroll = find.descendant(of: panelFinder, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Producto 15'), 180, scrollable: scroll);
    expect(find.text('Producto 15').hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(20, 110));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cerrar información'), findsNothing);
    expect(find.byType(AgroMapPanel), findsOneWidget);
    expect(map.camera.center, center);
    expect(map.camera.zoom, zoom);
    await tester.tap(find.byTooltip('Finca Norte · 16 productos'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cerrar información'), findsOneWidget);
    expect(find.byType(AgroMapPanel), findsNWidgets(2));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AgroMapPanel), findsOneWidget);
  });

  testWidgets('mapa → perfil público por ID → regresar conserva cámara y búsqueda', (tester) async {
    final service = _NoSession();
    final auth = AuthViewModel(supabaseService: service,
      profileRepository: ProfileRepository(supabaseService: service))..setRole(UserRole.buyer);
    addTearDown(auth.dispose);
    var opened = 0;
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => MapView(showTiles: false,
        locationRepository: _EmptyLocations(Future.value([zone])),
        productsRepository: _TestProducts([product('p1')]))),
      GoRoute(path: AppRoutes.publicProducerProfile, builder: (_, state) {
        opened++;
        expect(state.pathParameters['producerId'], 'p1');
        return Scaffold(appBar: AppBar(title: const Text('Perfil público de prueba')));
      }),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: auth,
      child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
    final mapState = tester.state(find.byType(MapView));
    final camera = tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
    camera.move(const LatLng(-1.67, -78.65), 11);
    await tester.enterText(find.byType(TextField).first, 'Guano');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await revealPanel(tester, find.text('Finca Norte'));
    await tester.tap(find.text('Finca Norte'));
    await tester.pumpAndSettle();
    await revealPanel(tester, find.text('Ver perfil del productor'));
    await tester.tap(find.text('Ver perfil del productor'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.byType(AppBar), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(MapView)), same(mapState));
    expect(camera.camera.center.latitude, closeTo(-1.67, .00001));
    expect(camera.camera.zoom, 11);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, 'Guano');
    expect(tester.takeException(), isNull);
  });

  for (final role in [UserRole.buyer, UserRole.producer]) {
    testWidgets('mapa compacto y cámara estable para ${role.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final previous = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = _TestLocation(LocationPermission.denied);
      addTearDown(() => GeolocatorPlatform.instance = previous);
      final service = _NoSession();
      final auth = AuthViewModel(
        supabaseService: service,
        profileRepository: ProfileRepository(supabaseService: service),
      )..setRole(role);
      addTearDown(auth.dispose);
      var assistantOpens = 0;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => MediaQuery(
              data: const MediaQueryData(
                textScaler: TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: MapView(
                showTiles: false,
                locationRepository: _EmptyLocations(Future.value([zone])),
                productsRepository: _TestProducts([product('p1')]),
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.assistant,
            builder: (_, _) {
              assistantOpens++;
              return const Scaffold(body: Text('Asistente existente'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: auth,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      final controller = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      controller.move(const LatLng(-2, -79), 10);
      await tester.pumpAndSettle();
      final surface = tester.widget<FlutterMap>(find.byType(FlutterMap));
      final sheet = tester.widget<DraggableScrollableSheet>(
        find.byType(DraggableScrollableSheet),
      );
      expect(sheet.initialChildSize, lessThan(.2));
      expect(sheet.maxChildSize, lessThanOrEqualTo(.65));
      final assistant = find.byTooltip('Abrir asistente AGRO+');
      void checkControls() {
        final button = tester.getRect(assistant);
        expect(assistant.hitTestable(), findsOneWidget);
        expect(
          button.overlaps(
            tester.getRect(
              find
                  .descendant(
                    of: find.byType(DraggableScrollableSheet),
                    matching: find.byType(Material),
                  )
                  .first,
            ),
          ),
          isFalse,
        );
        expect(
          button.overlaps(tester.getRect(find.byTooltip('Buscar cerca de mí'))),
          isFalse,
        );
        expect(
          button.overlaps(tester.getRect(find.byType(TextField).first)),
          isFalse,
        );
      }

      checkControls();
      sheet.controller!.jumpTo(sheet.maxChildSize);
      await tester.pumpAndSettle();
      checkControls();
      if (role == UserRole.producer) {
        await tester.tap(find.text('Recorridos'));
        await tester.pumpAndSettle();
        expect(find.text('Guardar punto frecuente'), findsOneWidget);
        expect(find.text('Recorridos compartidos'), findsNothing);
        await tester.tap(find.text('Productores'));
        await tester.pumpAndSettle();
      } else {
        expect(find.text('Recorridos'), findsNothing);
        expect(find.text('Recorridos compartidos'), findsOneWidget);
      }
      final searchBounds = tester.getRect(find.byType(TextField).first);
      await tester.tap(find.byType(TextField).first);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(TextField).first), searchBounds);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(tester.widget<FlutterMap>(find.byType(FlutterMap)), same(surface));
      expect(controller.camera.center.latitude, closeTo(-2, .001));
      expect(controller.camera.zoom, 10);
      expect(find.text('© OpenStreetMap'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Tomate');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final mapState = tester.state(find.byType(FlutterMap));
      final panelSize = sheet.controller!.size;
      await tester.tap(assistant);
      await tester.tap(assistant);
      await tester.pumpAndSettle();
      expect(find.text('Asistente existente'), findsOneWidget);
      expect(assistantOpens, 1);
      router.pop();
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(FlutterMap)), same(mapState));
      expect(controller.camera.center.latitude, closeTo(-2, .001));
      expect(controller.camera.zoom, 10);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'Tomate',
      );
      expect(sheet.controller!.size, panelSize);
      tester.view.physicalSize = const Size(430, 900);
      await tester.pumpAndSettle();
      checkControls();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('una lectura GPS tardía no interrumpe la exploración del mapa', (
    tester,
  ) async {
    final previous = GeolocatorPlatform.instance;
    final pending = Completer<Position>();
    final gps = _TestLocation(LocationPermission.whileInUse, pending: pending);
    GeolocatorPlatform.instance = gps;
    addTearDown(() => GeolocatorPlatform.instance = previous);
    await tester.pumpWidget(
      MaterialApp(
        home: MapView(
          showTiles: false,
          locationRepository: _EmptyLocations(),
          productsRepository: _TestProducts(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(gps.reads, 1);
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final controller = map.mapController!;
    await tester.drag(find.byType(FlutterMap), const Offset(80, 0));
    await tester.pumpAndSettle();
    final explored = controller.camera.center;
    pending.complete(
      await _TestLocation(LocationPermission.whileInUse).getCurrentPosition(),
    );
    await tester.pumpAndSettle();
    expect(controller.camera.center, explored);
    expect(find.bySemanticsLabel('Tu ubicación'), findsOneWidget);
    await tester.tap(find.byTooltip('Centrar mi ubicación'));
    await tester.pumpAndSettle();
    expect(controller.camera.zoom, 12);
    expect(controller.camera.center.longitude, closeTo(-78.65, .001));
    expect(gps.reads, 1);
    await tester.pumpWidget(const SizedBox());
  });

  test('map entries require a voluntary zone and an available product', () {
    expect(ProducerMapEntry.fromData([zone], [product('p2')]), isEmpty);
    expect(
      ProducerMapEntry.fromData([zone], [product('p1', quantity: 0)]),
      isEmpty,
    );
    final entries = ProducerMapEntry.fromData([zone], [product('p1')]);
    expect(entries, hasLength(1));
    expect(entries.single.products.single.id, 'product-1');
  });

  test('radius filtering starts only after location is available', () {
    final entries = ProducerMapEntry.fromData([zone], [product('p1')]);
    expect(ProducerMapEntry.withinRadius(entries, null, 5), hasLength(1));
    expect(
      ProducerMapEntry.withinRadius(entries, const LatLng(-1.67, -78.65), 5),
      hasLength(1),
    );
    expect(
      ProducerMapEntry.withinRadius(entries, const LatLng(-2.2, -78.65), 5),
      isEmpty,
    );
  });

  testWidgets(
    'la vista previa del mapa ignora GPS incluso con permiso concedido',
    (tester) async {
      final previous = GeolocatorPlatform.instance;
      final location = _TestLocation(LocationPermission.whileInUse);
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = previous);

      await tester.pumpWidget(
        MaterialApp(
          home: MapView(
            preview: true,
            locationRepository: _EmptyLocations(),
            productsRepository: _TestProducts(),
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(location.checks, 0);
      expect(location.reads, 0);
      expect(location.requests, 0);
      expect(find.byTooltip('Buscar cerca de mí'), findsNothing);
      expect(find.byTooltip('Centrar mi ubicación'), findsNothing);
    },
  );

  for (final permission in [
    LocationPermission.denied,
    LocationPermission.whileInUse,
  ]) {
    testWidgets('Mapa solo lee la ubicación autorizada: ${permission.name}', (
      tester,
    ) async {
      final previous = GeolocatorPlatform.instance;
      final location = _TestLocation(permission);
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = previous);

      await tester.pumpWidget(
        MaterialApp(
          home: MapView(
            locationRepository: _EmptyLocations(),
            productsRepository: _TestProducts(),
            showTiles: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final allowed = permission == LocationPermission.whileInUse;
      expect(location.reads, allowed ? 1 : 0);
      expect(location.requests, 0);
      expect(
        find.byTooltip('Buscar cerca de mí'),
        allowed ? findsNothing : findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Tu ubicación'),
        allowed ? findsOneWidget : findsNothing,
      );
      if (allowed) {
        final camera = tester
            .widget<FlutterMap>(find.byType(FlutterMap))
            .mapController!
            .camera;
        expect(camera.zoom, 12);
        expect(camera.center.longitude, closeTo(-78.65, .001));
      }
    });
  }

  testWidgets(
    'Mapa avisa al buscar cerca o pedir una ruta con Ubicación apagada',
    (tester) async {
      tester.view.physicalSize = const Size(860, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({
        'agro_device_feature_location': false,
      });
      final features = DeviceFeatures.instance;
      await features.load();
      addTearDown(() async {
        SharedPreferences.setMockInitialValues({});
        await features.load();
      });
      final previous = GeolocatorPlatform.instance;
      final location = _TestLocation(LocationPermission.whileInUse);
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = previous);

      final service = _NoSession();
      final auth = AuthViewModel(
        supabaseService: service,
        profileRepository: ProfileRepository(supabaseService: service),
      );
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: auth,
          child: MaterialApp(
            home: MapView(
              locationRepository: _EmptyLocations(Future.value([zone])),
              productsRepository: _TestProducts([product('p1')]),
              showTiles: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('Abrir permisos'), findsNothing);

      await tester.tap(find.byType(TextField).first);
      await tester.pump();
      final search = find.byType(TextField);
      await tester.enterText(search, 'sin coincidencias');
      await tester.pump();
      expect(find.byIcon(Icons.agriculture), findsNothing);
      await tester.enterText(search, zone.placeName);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.agriculture), findsOneWidget);
      expect(find.text('Abrir permisos'), findsNothing);

      await tester.tap(find.byTooltip('Buscar cerca de mí'));
      await tester.pumpAndSettle();
      expect(
        find.text('Activa Ubicación para buscar productores cerca de ti.'),
        findsOneWidget,
      );
      expect(find.text('Abrir permisos'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.agriculture));
      await tester.pumpAndSettle();
      await revealPanel(tester, find.text('Ver ruta y tiempo estimado'));
      await revealPanel(tester, find.text('Ver ruta y tiempo estimado'));
      await tester.tap(find.text('Ver ruta y tiempo estimado'));
      await tester.pumpAndSettle();
      expect(
        find.text('Activa Ubicación para calcular la ruta.'),
        findsOneWidget,
      );
      expect(find.text('Calcular ruta al productor'), findsNothing);
      expect(location.reads, 0);
      expect(location.requests, 0);

      await features.setEnabled(DeviceFeature.location, true);
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
      await revealPanel(tester, find.text('Finca Norte'));
      await tester.tap(find.text('Finca Norte'));
      await tester.pumpAndSettle();
      await revealPanel(tester, find.text('Ver ruta y tiempo estimado'));
      await tester.tap(find.text('Ver ruta y tiempo estimado'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compartir y calcular'));
      await tester.pumpAndSettle();
      expect(location.readAccuracies, [
        LocationAccuracy.high,
        LocationAccuracy.high,
      ]);
    },
  );

  testWidgets('empty live data shows a clear state without invented markers', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MapView(
          locationRepository: _EmptyLocations(),
          productsRepository: _TestProducts(),
          showTiles: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sin resultados'), findsOneWidget);
    expect(find.text('Revisar filtros').hitTestable(), findsOneWidget);
    await revealPanel(tester, find.text('Revisar filtros'));
    expect(find.text('Sin resultados'), findsOneWidget);
    expect(find.text('Revisar filtros'), findsOneWidget);
    expect(find.byIcon(Icons.agriculture), findsNothing);
  });

  testWidgets(
    'vacío con teclado mantiene una acción visible y limpiar no cambia cámara',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.6)),
            child: child!,
          ),
          home: MapView(
            showTiles: false,
            locationRepository: _EmptyLocations(),
            productsRepository: _TestProducts(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final surface = tester.widget<FlutterMap>(find.byType(FlutterMap));
      final camera = surface.mapController!;
      final mapState = tester.state(find.byType(FlutterMap));
      camera.move(const LatLng(-2, -79), 10);
      await tester.enterText(find.byType(TextField).first, 'Sin coincidencias');
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Abrir asistente AGRO+'), findsNothing);
      expect(find.text('Sin resultados'), findsOneWidget);
      expect(
        find.text('Quitar búsqueda y filtros').hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byTooltip('Filtrar productores').hitTestable(),
        findsOneWidget,
      );
      expect(
        tester.getRect(find.byType(TextField).first).bottom,
        lessThan(tester.getRect(find.text('Sin resultados')).top),
      );
      await tester.tap(find.text('Quitar búsqueda y filtros'));
      await tester.pumpAndSettle();
      expect(find.text('Revisar filtros').hitTestable(), findsOneWidget);
      expect(camera.camera.center.latitude, closeTo(-2, .001));
      expect(camera.camera.zoom, 10);
      expect(tester.state(find.byType(FlutterMap)), same(mapState));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('la marca compacta acompaña los datos sin ocultar el mapa', (
    tester,
  ) async {
    final locations = Completer<List<PublicProducerLocation>>();
    await tester.pumpWidget(
      MaterialApp(
        home: MapView(
          locationRepository: _EmptyLocations(locations.future),
          productsRepository: _TestProducts(),
          showTiles: false,
        ),
      ),
    );
    expect(find.text('Cargando productores…'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(AgroBrandLoading), findsOneWidget);
    expect(find.byType(AgroBrandMark), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 650));
    expect(find.byType(FlutterMap), findsOneWidget);

    locations.complete([]);
    await tester.pump();
    expect(find.byType(AgroBrandLoading), findsNothing);
    await revealPanel(tester, find.text('Revisar filtros'));
    expect(find.text('Sin resultados'), findsOneWidget);
  });

  testWidgets(
    'el mapa permanece visible mientras llegan las teselas y los productores',
    (tester) async {
      final tiles = _ControlledTiles();
      final locations = Completer<List<PublicProducerLocation>>();
      await tester.pumpWidget(
        MaterialApp(
          home: MapView(
            locationRepository: _EmptyLocations(locations.future),
            productsRepository: _TestProducts(),
            createTileProvider: () => tiles,
          ),
        ),
      );
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byType(AgroBrandLoading), findsOneWidget);

      const center = TileCoordinates(72, 129, 8);
      const offscreen = TileCoordinates(69, 129, 8);
      expect(tiles.pending, contains(center));
      expect(tiles.pending, contains(offscreen));
      tiles.pending.forEach((coordinates, image) {
        if (coordinates != center && coordinates != offscreen) {
          image.complete(_tileImage());
        }
      });
      await tester.pump();
      await tester.pump();
      expect(find.byType(FlutterMap), findsOneWidget);

      tiles.pending[center]!.complete(_tileImage());
      await tester.pump();
      await tester.pump();
      expect(find.byType(FlutterMap), findsOneWidget);

      locations.complete([]);
      await tester.pumpAndSettle();
      expect(find.byType(AgroBrandLoading), findsNothing);
      expect(find.byType(FlutterMap), findsOneWidget);
    },
  );

  testWidgets(
    'si falla una tesela permite usar el mapa y reintentar sin desmontarlo',
    (tester) async {
      final tiles = _ControlledTiles();
      await tester.pumpWidget(
        MaterialApp(
          home: MapView(
            locationRepository: _EmptyLocations(),
            productsRepository: _TestProducts(),
            createTileProvider: () => tiles,
          ),
        ),
      );
      const center = TileCoordinates(72, 129, 8);
      final failed = tiles.pending[center]!;
      failed.completeError(StateError('Tile unavailable'));
      await tester.pumpAndSettle();
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('No se pudo cargar el mapa.'), findsOneWidget);

      await tester.tap(find.byTooltip('Reintentar'));
      await tester.pump();
      expect(tiles.pending[center], isNot(same(failed)));
      expect(find.byType(AgroBrandLoading), findsOneWidget);
      for (final tile in tiles.pending.values) {
        if (!tile.isCompleted) tile.complete(_tileImage());
      }
      await tester.pumpAndSettle();
      expect(find.byType(FlutterMap), findsOneWidget);
    },
  );
  testWidgets('el error compacto se adapta a texto grande y conserva el mapa', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final locations = Completer<List<PublicProducerLocation>>();
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.8),
            disableAnimations: true,
          ),
          child: MapView(
            preview: true,
            showTiles: false,
            locationRepository: _EmptyLocations(locations.future),
            productsRepository: _TestProducts(),
          ),
        ),
      ),
    );
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(tester.takeException(), isNull);
    final camera = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController;
    locations.completeError(Exception('Sin conexión'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Reintentar'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(
      tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController,
      same(camera),
    );
    expect(tester.takeException(), isNull);
  });
}
