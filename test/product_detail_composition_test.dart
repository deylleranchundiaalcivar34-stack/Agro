import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/chat/data/models/contact_request.dart';
import 'package:proyecto_agro/features/chat/data/repositories/contact_requests_repository.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/contact_producer_button.dart';
import 'package:proyecto_agro/features/favorites/data/repositories/favorites_repository.dart';
import 'package:proyecto_agro/features/favorites/presentation/viewmodels/favorites_viewmodel.dart';
import 'package:proyecto_agro/features/map/data/models/public_producer_location.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_detail_view.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/direct_purchase_entry.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_photo_gallery.dart';

class _Service extends SupabaseService {
  @override
  User? get currentUser => null;
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
}

class _Auth extends AuthViewModel {
  _Auth(SupabaseService service, this.role)
    : super(
        supabaseService: service,
        profileRepository: ProfileRepository(supabaseService: service),
      );
  final UserRole role;
  @override
  UserRole get selectedRole => role;
  @override
  bool get isAuthenticated => true;
  @override
  User get currentUser => User(
    id: 'visitor',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '',
  );
}

class _Products extends ProductsRepository {
  _Products(SupabaseService service) : super(supabaseService: service);
  late AgriculturalProduct value;
  int reads = 0, dates = 0;
  @override
  Future<AgriculturalProduct?> getProduct(String id) async {
    reads++;
    return value;
  }

  @override
  Future<AgriculturalProduct?> getPublishedProduct(String id) => getProduct(id);
  @override
  Future<DateTime?> readPublicRealHarvestDate(String id) async {
    dates++;
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> getOrganicRecommendations(
    int category,
  ) async => [];
}

class _Model extends ProductsViewModel {
  _Model(_Products repo) : super(productsRepository: repo);
  @override
  Future<bool> hasPendingDirectPurchase(
    String account,
    String productId,
  ) async => false;
}

class _Contacts extends ContactRequestsRepository {
  _Contacts(SupabaseService service) : super(supabaseService: service);
  final events = StreamController<void>.broadcast();
  @override
  Stream<void> changes(String account) => events.stream;
  @override
  Future<ContactRequest?> readProductContact({
    required String account,
    required String productId,
  }) async => null;
}

const publicZone = PublicProducerLocation(
  producerId: 'farmer',
  alias: 'Finca El Guayabo',
  placeName: 'Portoviejo, Manabí',
  latitude: -1.05,
  longitude: -80.45,
);
AgriculturalProduct product({
  String phase = 'Venta directa',
  ProductUnit? unit = ProductUnit.kg,
  bool photos = false,
  String name = 'Mora de la finca',
  String? description =
      'Cosecha local.\n\nDescripción revisada por el productor.',
}) => AgriculturalProduct(
  id: 'p1',
  producerId: 'farmer',
  categoryId: 1,
  phaseId: 1,
  name: name,
  availableQuantity: 40,
  unitPrice: 3.125,
  unit: unit,
  isPublished: true,
  categoryName: 'Frutas',
  phaseName: phase,
  description: description,
  estimatedHarvestDate: DateTime(2030, 1, 15),
  realHarvestDate: phase == 'Venta directa' ? DateTime(2029, 12, 30) : null,
  fotografias: photos
      ? [
          'https://example.com/vertical.jpg',
          'https://example.com/horizontal.jpg',
        ]
      : const [],
);

void main() {
  late _Service service;
  late _Auth auth;
  late _Products repo;
  late _Model vm;
  late _Contacts contacts;
  late FavoritesViewModel favorites;
  late GoRouter router;
  setUp(() {
    service = _Service();
    repo = _Products(service);
    vm = _Model(repo);
    contacts = _Contacts(service);
    favorites = FavoritesViewModel(
      repository: FavoritesRepository(supabaseService: service),
    );
  });
  tearDown(() async {
    router.dispose();
    auth.dispose();
    vm.dispose();
    favorites.dispose();
    await contacts.events.close();
  });

  Future<void> render(
    WidgetTester tester, {
    AgriculturalProduct? value,
    UserRole role = UserRole.buyer,
    Size size = const Size(390, 844),
    double scale = 1,
    bool preview = false,
    Future<PublicProducerLocation?>? zone,
    bool reduced = false,
  }) async {
    repo.value = value ?? product();
    auth = _Auth(service, role);
    await auth.initialLoad;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    router = GoRouter(
      initialLocation: '/products/p1',
      routes: [
        GoRoute(
          path: '/products/:id',
          builder: (_, _) => ProductDetailView(
            productId: 'p1',
            preview: preview,
            producerLocation: zone ?? Future.value(publicZone),
            producerAvatar: Future.value(null),
            typesEnabled: false,
            organicEnabled: false,
          ),
        ),
        GoRoute(
          path: '/producer/:producerId',
          builder: (_, s) => Scaffold(
            body: Text('Perfil autorizado ${s.pathParameters['producerId']}'),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthViewModel>.value(value: auth),
          ChangeNotifierProvider<ProductsViewModel>.value(value: vm),
          ChangeNotifierProvider<FavoritesViewModel>.value(value: favorites),
          Provider<ContactRequestsRepository>.value(value: contacts),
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

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        160,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 40,
      );
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'primer vistazo reúne foto, nombre, fase, precio preciso y lote sin precio duplicado',
    (tester) async {
      await render(tester, value: product(photos: true));
      expect(
        tester.getSize(find.byType(ProductPhotoGallery)).height,
        lessThanOrEqualTo(190),
      );
      for (final label in [
        'Mora de la finca',
        'Venta directa',
        r'$3.125/kg',
        'Lote anunciado',
        '40 kg',
      ]) {
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      expect(find.text(r'$3.125/kg'), findsOneWidget);
      expect(find.text('Precio unitario publicado'), findsNothing);
      expect(
        find.textContaining('no confirma stock libre ni una reserva'),
        findsOneWidget,
      );
      expect(find.byType(DirectPurchaseEntry), findsOneWidget);
      expect(find.byType(ContactProducerButton), findsOneWidget);
      expect(find.text('Consultar al productor').hitTestable(), findsOneWidget);
      final images = tester.widgetList<CachedNetworkImage>(
        find.descendant(
          of: find.byType(ProductPhotoGallery),
          matching: find.byType(CachedNetworkImage),
        ),
      );
      expect(images, isNotEmpty);
      expect(images.every((image) => image.fit == BoxFit.contain), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final phase in [
    'Preventa',
    'Canales alternativos',
    'Aprovechamiento orgánico',
  ]) {
    testWidgets('fase $phase conserva su sentido comercial', (tester) async {
      await render(tester, value: product(phase: phase));
      expect(find.text(phase), findsOneWidget);
      if (phase == 'Preventa') {
        expect(find.text('Cosecha estimada'), findsOneWidget);
        expect(find.text('Fecha estimada: 15/01/2030'), findsOneWidget);
        expect(
          find.text('Cosecha futura; no disponible de inmediato.'),
          findsOneWidget,
        );
      } else if (phase == 'Canales alternativos') {
        expect(
          find.textContaining('Aptitud de uso y disponibilidad por confirmar'),
          findsOneWidget,
        );
      } else {
        expect(find.text(r'$3.125/kg'), findsNothing);
        expect(find.text('Para aprovechamiento'), findsOneWidget);
        expect(
          find.textContaining('No se anuncia para consumo'),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'unidad ausente no se convierte en kg ni se pierde precisión del precio',
    (tester) async {
      await render(tester, value: product(unit: null));
      expect(find.text(r'$3.125'), findsOneWidget);
      expect(find.text('Unidad sin registrar'), findsOneWidget);
      expect(find.text('40 (unidad sin registrar)'), findsOneWidget);
      expect(find.text(r'$3.125/kg'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'descripción y fechas se expanden sin lecturas repetidas ni desplazar las acciones inferiores',
    (tester) async {
      final p = product();
      await render(tester, value: p);
      expect(find.text(p.description!), findsNothing);
      expect(find.text('Cosecha real confirmada'), findsNothing);
      final footerY = tester.getTopLeft(find.byType(ContactProducerButton)).dy;
      await reveal(tester, find.text('Descripción'));
      await tester.tap(find.text('Descripción'));
      await tester.pumpAndSettle();
      expect(find.text(p.description!), findsOneWidget);
      expect(find.byType(SelectableText), findsOneWidget);
      await reveal(tester, find.text('Detalles del lote'));
      await tester.tap(find.text('Detalles del lote'));
      await tester.pumpAndSettle();
      expect(find.text('Fecha estimada de cosecha'), findsOneWidget);
      expect(find.text('15/01/2030'), findsOneWidget);
      expect(find.text('Cosecha real confirmada'), findsOneWidget);
      expect(find.text('30/12/2029'), findsOneWidget);
      expect(tester.getTopLeft(find.byType(ContactProducerButton)).dy, footerY);
      expect(repo.reads, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'productor público abre el perfil existente y regresar conserva la lectura',
    (tester) async {
      await render(tester);
      await reveal(tester, find.text('Ver perfil y recorridos públicos'));
      await tester.tap(find.text('Ver perfil y recorridos públicos'));
      await tester.pumpAndSettle();
      expect(find.text('Perfil autorizado farmer'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(repo.reads, 1);
      expect(find.text('Finca El Guayabo'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'no ofrece perfil ni recorridos cuando no hay zona pública autorizada',
    (tester) async {
      await render(tester, zone: Future.value(null));
      await reveal(tester, find.text('Ubicación no publicada'));
      expect(find.text('Ver perfil y recorridos públicos'), findsNothing);
      expect(find.text('Productor de AGRO+'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'previsualización administrativa mantiene la ficha sin acciones comerciales',
    (tester) async {
      await render(tester, preview: true, role: UserRole.admin);
      expect(find.byType(DirectPurchaseEntry), findsNothing);
      expect(find.byType(ContactProducerButton), findsNothing);
      expect(find.text('Ver perfil y recorridos públicos'), findsNothing);
      expect(find.text(r'$3.125/kg'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final config in [
    (const Size(320, 568), 1.8),
    (const Size(760, 500), 1.4),
  ]) {
    testWidgets('detalle adaptable en ${config.$1} y texto ${config.$2}', (
      tester,
    ) async {
      await render(
        tester,
        size: config.$1,
        scale: config.$2,
        reduced: true,
        value: product(
          name:
              'Mora de cosecha local con nombre extenso y descripción completa',
        ),
      );
      for (final label in ['Descripción', 'Detalles del lote']) {
        await reveal(tester, find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Consultar al productor').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
