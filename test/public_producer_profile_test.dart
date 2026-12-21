import 'dart:async';

import 'package:flutter/material.dart';
import 'package:proyecto_agro/core/widgets/skeleton_block.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/router/navigation.dart';
import 'package:proyecto_agro/features/map/data/models/public_producer_location.dart';
import 'package:proyecto_agro/features/map/data/repositories/public_location_repository.dart';
import 'package:proyecto_agro/features/profile/data/models/public_contact_profile.dart';
import 'package:proyecto_agro/features/profile/data/repositories/public_contact_profile_repository.dart';
import 'package:proyecto_agro/features/profile/presentation/views/public_producer_profile_view.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/shared_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_sharing_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/shared_journeys_view.dart';

const producer = '00000000-0000-0000-0000-000000000001';
AgriculturalProduct lot({
  bool published = true,
  String phase = 'Venta directa',
}) => AgriculturalProduct(
  id: 'product-1',
  producerId: producer,
  categoryId: 1,
  phaseId: 1,
  name: 'Mora pública',
  availableQuantity: 5,
  unitPrice: 2,
  isPublished: published,
  categoryName: 'Frutas',
  phaseName: phase,
);

class Locations extends PublicLocationRepository {
  Locations() : super(supabaseService: SupabaseService());
  bool fail = false;
  Completer<PublicProducerLocation?>? pending;
  @override
  Future<PublicProducerLocation?> getPublishedForProducer(String id) async {
    if (pending != null) return pending!.future;
    if (fail) throw StateError('offline');
    return const PublicProducerLocation(
      producerId: producer,
      alias: 'Productor público',
      placeName: 'Zona compartida',
      latitude: -1.6,
      longitude: -78.6,
    );
  }
}

class Products extends ProductsRepository {
  Products() : super(supabaseService: SupabaseService());
  List<AgriculturalProduct> rows = [lot()];
  AgriculturalProduct? current = lot();
  @override
  Future<List<AgriculturalProduct>> getPublishedProductsForProducer(
    String id,
  ) async => rows;
  @override
  Future<AgriculturalProduct?> getPublishedProduct(String id) async => current;
}

class Contacts extends PublicContactProfileRepository {
  Contacts() : super(supabaseService: SupabaseService());
  @override
  Future<Map<String, PublicContactProfile>> getMany(
    Iterable<String> ids,
  ) async => {};
}

class Journeys extends JourneySharingRepository {
  Completer<Map<String, dynamic>>? pending;
  bool denied = false;
  bool permissionDenied = false;
  List<Map<String, dynamic>> rows = [];
  @override
  Future<Map<String, dynamic>> list() async {
    if (pending != null) return pending!.future;
    if (permissionDenied) throw JourneySharingAccessDenied();
    if (denied) throw StateError('Acceso denegado');
    return {
      'servidor_at': DateTime.now().toUtc().toIso8601String(),
      'recorridos': rows,
    };
  }

  @override
  Stream<JourneySharingSignal> changes({
    String topic = 'agro-recorridos-compartidos',
  }) => const Stream.empty();
}

Map<String, dynamic> journey(
  String id,
  String owner, {
  String state = 'programada',
}) => {
  'id': id,
  'productor': owner,
  'titulo': 'Ruta $id',
  'estado': state,
  'puntos': [
    {
      'nombre': 'Punto publicado',
      'latitud': -1.6,
      'longitud': -78.6,
      'horario': null,
      'estado': 'pendiente',
    },
  ],
  'ubicacion': null,
};

void main() {
  late Products products;
  late Locations locations;
  late Journeys journeys;
  setUp(() {
    products = Products();
    locations = Locations();
    journeys = Journeys();
  });
  Widget profile() => PublicProducerProfileView(
    producerId: producer,
    productsRepository: products,
    locationRepository: locations,
    contactProfilesRepository: Contacts(),
    journeysRepository: journeys,
    showMapTiles: false,
  );
  testWidgets(
    'scroll guardado y expansión de zona no comparten clave al recrear perfil',
    (tester) async {
      final bucket = PageStorageBucket();
      Widget app(bool visible) => MaterialApp(
        home: PageStorage(
          bucket: bucket,
          child: visible ? profile() : const SizedBox(),
        ),
      );
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -260));
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Ver zona en el mapa'), findsOneWidget);
      expect(find.text('Mora pública'), findsOneWidget);
    },
  );
  testWidgets(
    'actualización periódica de vacío no sustituye texto por skeleton',
    (tester) async {
      await tester.pumpWidget(MaterialApp(home: profile()));
      await tester.pumpAndSettle();
      final pending = journeys.pending = Completer<Map<String, dynamic>>();
      await tester.pump(const Duration(seconds: 20));
      expect(
        find.textContaining('no tiene recorridos públicos'),
        findsOneWidget,
      );
      expect(find.byType(SkeletonBlock), findsNothing);
      pending.complete({
        'recorridos': [],
        'servidor_at': DateTime.now().toUtc().toIso8601String(),
      });
      await tester.pumpAndSettle();
    },
  );

  testWidgets('recargar con mapa expandido conserva contenido, mapa y scroll', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: profile()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver zona en el mapa'));
    await tester.pumpAndSettle();
    final mapState = tester.state(find.byType(FlutterMap));
    final list = tester.widget<ListView>(find.byType(ListView));
    final offset = list.controller!.offset;
    final refresh = tester.state<RefreshIndicatorState>(
      find.byType(RefreshIndicator),
    );
    final pending = locations.pending = Completer<PublicProducerLocation?>();
    final refreshing = refresh.show();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(tester.state(find.byType(FlutterMap)), same(mapState));
    locations.pending = null;
    pending.complete(await locations.getPublishedForProducer(producer));
    await tester.pumpAndSettle();
    await refreshing;
    expect(tester.state(find.byType(FlutterMap)), same(mapState));
    expect(list.controller!.offset, closeTo(offset, 1));
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'sin recorridos informa vacío; permisos denegados no se presentan como vacío',
    (tester) async {
      await tester.pumpWidget(MaterialApp(home: profile()));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Este productor no tiene recorridos públicos disponibles para visualizar.',
        ),
        findsOneWidget,
      );
      journeys.permissionDenied = true;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(home: profile()));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tu cuenta no tiene permiso'), findsOneWidget);
      expect(find.text('Recorridos no disponibles. Reintentar'), findsNothing);
      expect(
        find.text(
          'Este productor no tiene recorridos públicos disponibles para visualizar.',
        ),
        findsNothing,
      );
    },
  );
  testWidgets(
    'detalle → perfil → mismo producto → regresar conserva perfil y desplazamiento',
    (tester) async {
      var detailOpens = 0;
      final router = GoRouter(
        initialLocation: '/start',
        routes: [
          GoRoute(
            path: '/start',
            builder: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () => context.pushOnce('/products/product-1'),
                child: const Text('Abrir lote'),
              ),
            ),
          ),
          GoRoute(
            path: '/products/:id',
            builder: (context, state) {
              detailOpens++;
              return Scaffold(
                body: TextButton(
                  onPressed: () => context.pushOnce('/producer/$producer'),
                  child: Text('Detalle ${state.pathParameters['id']}'),
                ),
              );
            },
          ),
          GoRoute(path: '/producer/:id', builder: (_, _) => profile()),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abrir lote'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Detalle product-1'));
      await tester.pumpAndSettle();
      expect(find.text('Reputacion'), findsNothing);
      await tester.ensureVisible(find.text('Mora pública'));
      await tester.pumpAndSettle();
      final profileState = tester.state(find.byType(PublicProducerProfileView));
      final position = tester
          .widget<ListView>(find.byType(ListView))
          .controller!
          .offset;
      await tester.tap(find.text('Mora pública'));
      await tester.pumpAndSettle();
      expect(find.text('Detalle product-1'), findsOneWidget);
      expect(detailOpens, greaterThan(1));
      router.pop();
      await tester.pumpAndSettle();
      expect(
        identical(
          tester.state(find.byType(PublicProducerProfileView)),
          profileState,
        ),
        true,
      );
      expect(
        tester.widget<ListView>(find.byType(ListView)).controller!.offset,
        closeTo(position, 1),
      );
    },
  );
  testWidgets('producto oculto/eliminado se retira sin abrir otra pantalla', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: profile()));
    await tester.pumpAndSettle();
    products.current = null;
    products.rows = [];
    await tester.ensureVisible(find.text('Mora pública'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mora pública'));
    await tester.pumpAndSettle();
    expect(
      find.text('Esta publicación ya no está disponible en el perfil.'),
      findsOneWidget,
    );
    expect(
      find.text('Este productor no tiene productos disponibles.'),
      findsOneWidget,
    );
    expect(find.byType(PublicProducerProfileView), findsOneWidget);
  });
  testWidgets(
    'filtra privados y orgánicos; abre solo el recorrido autorizado del productor',
    (tester) async {
      products.rows = [
        lot(published: false),
        lot(phase: 'Aprovechamiento orgánico'),
      ];
      journeys.rows = [
        journey('publico', producer),
        journey('ajeno', 'otro'),
        journey('terminado', producer, state: 'completada'),
      ];
      await tester.pumpWidget(MaterialApp(home: profile()));
      await tester.pumpAndSettle();
      expect(find.text('Mora pública'), findsNothing);
      final route = find.text('Ruta publico');
      await tester.ensureVisible(route);
      await tester.pumpAndSettle();
      expect(find.text('Ruta ajeno'), findsNothing);
      expect(find.text('Ruta terminado'), findsNothing);
      await tester.tap(route);
      await tester.pumpAndSettle();
      final map = tester.widget<SharedJourneysView>(
        find.byType(SharedJourneysView),
      );
      expect(map.producerId, producer);
      expect(map.initialJourneyId, 'publico');
      expect(find.byType(FlutterMap), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(FlutterMap), findsNothing);
      expect(find.byType(PublicProducerProfileView), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'carga, error recuperable y falta de autorización no exponen recorridos',
    (tester) async {
      locations.fail = true;
      journeys.denied = true;
      await tester.pumpWidget(MaterialApp(home: profile()));
      await tester.pumpAndSettle();
      expect(
        find.text('No se pudo cargar el perfil. Intenta de nuevo.'),
        findsOneWidget,
      );
      locations.fail = false;
      products.rows = [];
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Productor público'), findsOneWidget);
      expect(
        find.text('Este productor no tiene productos disponibles.'),
        findsOneWidget,
      );
      expect(find.textContaining('Recorridos no disponibles'), findsOneWidget);
      expect(find.byType(SharedJourneysView), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
