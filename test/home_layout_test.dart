import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/core/widgets/skeleton_block.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/home/presentation/views/home_view.dart';
import 'package:proyecto_agro/features/map/data/models/public_producer_location.dart';
import 'package:proyecto_agro/features/map/data/repositories/public_location_repository.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_category.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/data/repositories/product_search_history.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_search_field.dart';
import 'package:proyecto_agro/features/weather/data/models/weather_forecast.dart';
import 'package:proyecto_agro/features/weather/data/repositories/open_meteo_weather_repository.dart';
import 'package:proyecto_agro/features/weather/presentation/viewmodels/weather_viewmodel.dart';
import 'package:proyecto_agro/features/weather/presentation/widgets/weather_summary_card.dart';

class _Service extends SupabaseService {
  @override
  User? get currentUser => null;
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
}

class _Auth extends AuthViewModel {
  _Auth(SupabaseService service)
    : super(
        supabaseService: service,
        profileRepository: ProfileRepository(supabaseService: service),
      );
  @override
  String get displayName => 'Ana';
  @override
  User get currentUser => User(
    id: 'me',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '',
  );
}

AgriculturalProduct product(
  int i, {
  String producer = 'other',
  bool published = true,
  String phase = 'Venta directa',
}) => AgriculturalProduct(
  id: 'p$i',
  producerId: producer,
  categoryId: 1,
  phaseId: 1,
  name: 'Producto $i',
  availableQuantity: 12,
  unitPrice: 2,
  unit: ProductUnit.kg,
  isPublished: published,
  categoryName: 'Frutas',
  phaseName: phase,
);

class _Products extends ProductsRepository {
  _Products(SupabaseService service) : super(supabaseService: service);
  List<AgriculturalProduct> rows = [
    product(0, published: false),
    product(1, producer: 'me'),
    product(2, phase: 'Aprovechamiento orgánico'),
    product(3, phase: 'Preventa'),
    product(4),
    product(5),
    product(6),
    product(7),
  ];
  int reads = 0;
  bool fails = false;
  Completer<void>? pending;
  @override
  Future<List<AgriculturalProduct>> getPublishedProducts() async {
    reads++;
    await pending?.future;
    if (fails) throw StateError('sin conexión');
    return rows;
  }

  @override
  Future<List<AgriculturalCategory>> getCategories() async => [];
}

const location = PublicProducerLocation(
  producerId: 'me',
  alias: 'Mi finca',
  placeName: 'Zona autorizada',
  latitude: -1.6,
  longitude: -78.6,
);
final forecast = WeatherForecast(
  temperatureCelsius: 21,
  relativeHumidity: 70,
  weatherCode: 3,
  days: [
    WeatherForecastDay(
      date: DateTime(2026, 12, 23),
      minimumCelsius: 12,
      maximumCelsius: 24,
      precipitationProbability: 40,
    ),
  ],
  timezone: 'America/Guayaquil',
  fetchedAt: DateTime(2026, 12, 23, 12),
);

class _Locations extends PublicLocationRepository {
  _Locations(SupabaseService service) : super(supabaseService: service);
  PublicProducerLocation? value = location;
  @override
  Future<PublicProducerLocation?> getMine() async => value;
}

class _Forecasts extends OpenMeteoWeatherRepository {
  int reads = 0;
  bool fails = false;
  @override
  Future<WeatherForecast> fetchForecast({
    required double latitude,
    required double longitude,
    bool forceRefresh = false,
  }) async {
    reads++;
    if (fails) throw StateError('sin conexión');
    return forecast;
  }
}

void main() {
  late _Service service;
  late _Auth auth;
  late _Products repo;
  late ProductsViewModel products;
  late _Locations locations;
  late _Forecasts forecasts;
  late WeatherViewModel weather;
  late GoRouter router;

  setUp(() async {
    service = _Service();
    auth = _Auth(service);
    await auth.initialLoad;
    repo = _Products(service);
    products = ProductsViewModel(productsRepository: repo);
    locations = _Locations(service);
    forecasts = _Forecasts();
    weather = WeatherViewModel(
      locationRepository: locations,
      weatherRepository: forecasts,
    );
  });
  tearDown(() {
    router.dispose();
    auth.dispose();
    products.dispose();
    weather.dispose();
  });

  Future<void> render(
    WidgetTester tester, {
    bool producer = true,
    Size size = const Size(390, 1800),
    double scale = 1,
    bool reduced = false,
  }) async {
    auth.setRole(producer ? UserRole.producer : UserRole.buyer);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const HomeView()),
        for (final path in [
          '/products',
          '/products/:id',
          '/assistant',
          '/profile/support',
          '/map',
          '/profile/public-location',
          '/profile/reportes',
        ])
          GoRoute(
            path: path,
            builder: (_, state) => Scaffold(body: Text('Destino ${state.uri}')),
          ),
      ],
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthViewModel>.value(value: auth),
          ChangeNotifierProvider<ProductsViewModel>.value(value: products),
          ChangeNotifierProvider<WeatherViewModel>.value(value: weather),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: reduced,
            ),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final producer in [true, false]) {
    testWidgets('Inicio respeta rol, historial y publicaciones: $producer', (
      tester,
    ) async {
      await weather.load();
      await render(tester, producer: producer);
      expect(find.text('Hola, Ana'), findsOneWidget);
      expect(find.text('Explorar categorías'), findsNothing);
      final field = tester.widget<ProductSearchField>(
        find.byType(ProductSearchField),
      );
      expect(field.account, 'me');
      expect(field.scope, ProductSearchScope.catalogue);
      expect(
        find.text(producer ? 'Inventario' : 'Mis pedidos'),
        findsOneWidget,
      );
      expect(
        find.text(producer ? 'Recorridos' : 'Mis visitas'),
        findsOneWidget,
      );
      expect(find.text('Reportes'), producer ? findsOneWidget : findsNothing);
      expect(
        find.byType(WeatherSummaryCard),
        producer ? findsOneWidget : findsNothing,
      );
      expect(find.text('Producto 0'), findsNothing);
      expect(find.text('Producto 2'), findsNothing);
      expect(find.text('Producto 1'), producer ? findsNothing : findsOneWidget);
      expect(find.text('Producto 6'), findsNothing);
      expect(find.byType(ListView), findsOneWidget);
      expect(find.text('Ir a mis conversaciones'), findsNothing);
      if (producer) {
        expect(
          find.textContaining('No disponible de inmediato'),
          findsOneWidget,
        );
        expect(find.text(r'$2.00/kg'), findsNWidgets(2));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('servicios compactos y herramientas alineadas con ciudad larga', (
    tester,
  ) async {
    locations.value = const PublicProducerLocation(
      producerId: 'me',
      alias: 'Mi finca',
      placeName: 'San Pedro de Pelileo, Tungurahua · zona aproximada',
      latitude: -1.6,
      longitude: -78.6,
    );
    await weather.load();
    await render(tester);
    final weatherCard = find.byType(WeatherSummaryCard);
    final assistantCard = find
        .ancestor(
          of: find.text('Asistente AGRO+'),
          matching: find.byType(Material),
        )
        .first;
    expect(tester.getSize(weatherCard).height, lessThan(130));
    expect(
      tester.getBottomLeft(weatherCard).dy,
      lessThan(tester.getTopLeft(assistantCard).dy),
    );
    expect(tester.getSize(assistantCard).height, lessThan(100));
    final inventory = tester.getTopLeft(find.text('Inventario'));
    expect(tester.getTopLeft(find.text('Recorridos')).dy, inventory.dy);
    expect(
      tester.getTopLeft(find.text('Reportes')).dy,
      closeTo(inventory.dy, 1),
    );
    expect(find.byIcon(Icons.search_rounded), findsOneWidget);
    expect(find.text('Producto 5'), findsNothing);
    expect(find.text('Decisiones con Gemini'), findsNothing);
    expect(find.text('Explorar mis análisis'), findsNothing);
    await tester.ensureVisible(find.text('Reportes'));
    await tester.tap(find.text('Reportes'));
    await tester.pumpAndSettle();
    expect(find.text('Destino /profile/reportes'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final config in [
    (320.0, 1.8),
    (360.0, 1.0),
    (390.0, 1.0),
    (1100.0, 1.0),
  ]) {
    testWidgets('Inicio adaptable ${config.$1} px texto ${config.$2}', (
      tester,
    ) async {
      await weather.load();
      await render(
        tester,
        size: Size(config.$1, 700),
        scale: config.$2,
        reduced: true,
      );
      final scroll = find
          .descendant(
            of: find.byType(HomeView),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('¿Necesitas ayuda?'),
        180,
        scrollable: scroll,
        maxScrolls: 30,
      );
      expect(
        tester.getCenter(find.text('¿Necesitas ayuda?')).dx,
        closeTo(tester.getCenter(find.byType(ListView)).dx, 1),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(ListView)).width,
        lessThanOrEqualTo(760),
      );
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'producto, asistente y ayuda regresan sin recargar ni perder scroll',
    (tester) async {
      await weather.load();
      await render(tester);
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      for (final (label, path) in [
        ('Producto 4', '/products/p4'),
        ('Asistente AGRO+', '/assistant'),
        ('¿Necesitas ayuda?', '/profile/support'),
        ('Reportes', '/profile/reportes'),
      ]) {
        await tester.ensureVisible(find.text(label));
        final offset = scroll.pixels;
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.text('Destino $path'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(scroll.pixels, offset);
        expect(repo.reads, 1);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('búsqueda envía texto al catálogo existente', (tester) async {
    await render(tester, producer: false);
    await tester.enterText(find.byType(TextField), 'Mora');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Destino /products?q=Mora'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (label, path) in [
    ('Ver catálogo', '/products'),
    ('Productores de tu zona', '/map'),
  ]) {
    testWidgets('$label mantiene destino existente', (tester) async {
      await render(tester, producer: false);
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text('Destino $path'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('carga, vacío y error no bloquean Inicio', (tester) async {
    repo.pending = Completer<void>();
    await render(tester, producer: false);
    expect(find.byType(SkeletonBlock), findsOneWidget);
    repo.rows = [];
    repo.pending!.complete();
    await tester.pumpAndSettle();
    expect(
      find.text('Aún no hay publicaciones para descubrir.'),
      findsOneWidget,
    );
    repo.fails = true;
    await products.loadCatalogue(force: true);
    await tester.pumpAndSettle();
    expect(find.text('No pudimos cargar las publicaciones.'), findsOneWidget);
    repo.fails = false;
    repo.rows = [product(8)];
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Producto 8'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('clima se expande y contrae sin salir de Inicio ni recargar', (
    tester,
  ) async {
    await weather.load();
    await render(tester, reduced: true);
    expect(find.text('21 °C · Nublado'), findsOneWidget);
    await tester.tap(find.text('21 °C · Nublado'));
    await tester.pumpAndSettle();
    expect(find.text('21°'), findsOneWidget);
    expect(find.text('Hola, Ana'), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/home');
    expect(find.byType(AppBar), findsNothing);
    expect(forecasts.reads, 1);
    await tester.tap(find.text('21 °C · Nublado'));
    await tester.pumpAndSettle();
    expect(find.text('21°'), findsNothing);
    await tester.tap(find.text('Asistente AGRO+'));
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Hola, Ana'), findsOneWidget);
    expect(repo.reads, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'clima sin zona o conexión permite recuperación dentro de Inicio',
    (tester) async {
      locations.value = null;
      await weather.load();
      await render(tester, size: const Size(320, 1500), scale: 1.8);
      await tester.tap(find.byType(ExpansionTile));
      await tester.pumpAndSettle();
      expect(find.text('Registrar zona'), findsOneWidget);
      locations.value = location;
      forecasts.fails = true;
      await weather.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Clima no disponible'), findsOneWidget);
      forecasts.fails = false;
      await tester.ensureVisible(find.text('Reintentar'));
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('21°'), findsOneWidget);
      forecasts.fails = true;
      await weather.refresh();
      await tester.pumpAndSettle();
      expect(
        find.text('Mostrando el último pronóstico guardado.'),
        findsOneWidget,
      );
      expect(router.routeInformationProvider.value.uri.path, '/home');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
