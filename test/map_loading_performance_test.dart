import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/features/map/presentation/viewmodels/map_producers_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/map/data/models/public_producer_location.dart';
import 'package:proyecto_agro/features/map/data/repositories/public_location_repository.dart';
import 'package:proyecto_agro/features/map/presentation/views/map_view.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';

class _Locations extends PublicLocationRepository {
  _Locations() : super(supabaseService: SupabaseService());
  int calls = 0;
  @override
  Future<List<PublicProducerLocation>> listPublished() async {
    calls++;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return const [
      PublicProducerLocation(
        producerId: 'qa',
        alias: 'Prueba',
        placeName: 'Ambato',
        latitude: -1.67,
        longitude: -78.65,
      ),
    ];
  }
}

class _Products extends ProductsRepository {
  _Products() : super(supabaseService: SupabaseService());
  int calls = 0;
  bool fail = false;
  @override
  Future<List<AgriculturalProduct>> getPublishedProductsForProducers(
    Iterable<String> ids,
  ) async {
    calls++;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (fail) throw Exception('Sin conexión');
    return [
      AgriculturalProduct(
        id: 'qa-product',
        producerId: 'qa',
        categoryId: 1,
        phaseId: 1,
        name: 'Mora',
        availableQuantity: 2,
        unitPrice: 1,
        isPublished: true,
        categoryName: 'Frutas',
        phaseName: 'Preventa',
      ),
    ];
  }
}

void main() {
  testWidgets('comparación controlada de espera y consultas del mapa', (
    tester,
  ) async {
    final locations = _Locations();
    final products = _Products();
    await tester.pumpWidget(
      MaterialApp(
        home: MapView(
          preview: true,
          showTiles: false,
          locationRepository: locations,
          productsRepository: products,
        ),
      ),
    );
    final initiallyVisible = find.byType(FlutterMap).evaluate().isNotEmpty;
    expect(initiallyVisible, isTrue);
    await tester.pump(const Duration(milliseconds: 500));
    final midwayVisible = find.byType(FlutterMap).evaluate().isNotEmpty;
    expect(midwayVisible, isTrue);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(locations.calls, 1);
    expect(products.calls, 1);
    debugPrint(
      'MAPA CONTROLADO: visible al primer frame=$initiallyVisible; a 500 ms=$midwayVisible; datos=1000 ms; ubicaciones=${locations.calls}; productos=${products.calls}',
    );
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'el ViewModel comparte consultas y conserva datos ante errores y reintentos',
    (tester) async {
      final locations = _Locations();
      final products = _Products();
      final model = MapProducersViewModel(
        locations: locations,
        products: products,
      );
      addTearDown(model.dispose);
      final first = model.load();
      expect(identical(first, model.load()), isTrue);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await first;
      expect(model.entries, hasLength(1));
      final saved = model.entries;
      await model.load();
      expect(locations.calls, 1);
      expect(products.calls, 1);
      products.fail = true;
      final failed = model.load(force: true);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await failed;
      expect(model.error, isNotNull);
      expect(model.entries, same(saved));
      expect(model.loading, isFalse);
      products.fail = false;
      final retry = model.load(force: true);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await retry;
      expect(model.error, isNull);
      expect(model.entries, hasLength(1));
      expect(locations.calls, 3);
      expect(products.calls, 3);
    },
  );
  testWidgets(
    'el timeout no permite que una respuesta vieja inicie otra consulta',
    (tester) async {
      final products = _Products();
      final model = MapProducersViewModel(
        locations: _Locations(),
        products: products,
        timeout: const Duration(milliseconds: 200),
      );
      addTearDown(model.dispose);
      final pending = model.load();
      await tester.pump(const Duration(milliseconds: 200));
      await pending;
      expect(model.error, isNotNull);
      expect(model.loading, isFalse);
      await tester.pump(const Duration(milliseconds: 300));
      expect(products.calls, 0);
      expect(model.entries, isEmpty);
    },
  );
  testWidgets('volver al mapa conserva cámara, búsqueda y consultas', (
    tester,
  ) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    final locations = _Locations();
    final products = _Products();
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: active,
          child: MapView(
            preview: true,
            showTiles: false,
            locationRepository: locations,
            productsRepository: products,
          ),
          builder: (_, enabled, child) =>
              TickerMode(enabled: enabled, child: child!),
        ),
      ),
    );
    final controller = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    controller.move(const LatLng(-2, -79), 10);
    await tester.pump();
    await tester.tap(find.byTooltip('Buscar en el mapa'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Mora');
    await tester.pump();
    active.value = false;
    await tester.pump();
    active.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(controller.camera.center.latitude, closeTo(-2, .001));
    expect(controller.camera.zoom, 10);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Mora',
    );
    expect(locations.calls, 1);
    expect(products.calls, 1);
    await tester.pumpWidget(const SizedBox());
  });
}
