import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/behavior/device_features.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/widgets/agro_loading.dart';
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
  _TestLocation(this.permission);

  final LocationPermission permission;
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
        find.text('Productores cerca de ti'),
        allowed ? findsOneWidget : findsNothing,
      );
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
      await tester.tap(find.text('Finca Norte'));
      await tester.pumpAndSettle();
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
    expect(find.textContaining('Aun no hay productores'), findsOneWidget);
    expect(find.byIcon(Icons.agriculture), findsNothing);
  });

  testWidgets(
    'el brote solo se mueve al esperar datos y se quita al responder',
    (tester) async {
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
      final lift = find.descendant(
        of: find.byType(AgroLoading),
        matching: find.byType(AgroLift),
      );
      expect(find.text('Cargando el mapa y los productos…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 180));
      expect(tester.widget<AgroLift>(lift).progress, 1);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<AgroLift>(lift).progress, lessThan(1));

      locations.complete([]);
      await tester.pump();
      expect(find.byType(AgroLoading), findsNothing);
      expect(find.textContaining('Aun no hay productores'), findsOneWidget);
    },
  );

  testWidgets(
    'revela el mapa después de la última tesela visible y los datos',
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
      expect(find.byType(FlutterMap), findsNothing);
      expect(find.byType(AgroModuleLoading), findsOneWidget);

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
      expect(find.byType(FlutterMap), findsNothing);

      tiles.pending[center]!.complete(_tileImage());
      await tester.pump();
      await tester.pump();
      expect(find.byType(FlutterMap), findsNothing);

      locations.complete([]);
      await tester.pumpAndSettle();
      expect(find.byType(AgroModuleLoading), findsNothing);
      expect(find.byType(FlutterMap), findsOneWidget);
    },
  );

  testWidgets(
    'si falla una tesela visible mantiene el mapa cubierto y permite reintentar',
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
      expect(find.byType(FlutterMap), findsNothing);
      expect(find.textContaining('OpenStreetMap'), findsOneWidget);

      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      expect(tiles.pending[center], isNot(same(failed)));
      expect(find.byType(AgroModuleLoading), findsOneWidget);
      for (final tile in tiles.pending.values) {
        if (!tile.isCompleted) tile.complete(_tileImage());
      }
      await tester.pumpAndSettle();
      expect(find.byType(FlutterMap), findsOneWidget);
    },
  );
}
