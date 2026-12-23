import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/data/repositories/profile_repository.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_detail_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'ProductsRepository obtiene fecha_real_cosecha acotada y degrada ante PGRST202',
    () async {
      var missingRpc = false;
      final calls = <String>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          final last = request.url.pathSegments.last;
          calls.add(last);
          if (last == 'productos') {
            return http.Response(
              jsonEncode({
                'id_producto': 'p-papa',
                'id_productor': 'prod-1',
                'id_categoria': 1,
                'id_fase_actual': 2,
                'nombre_producto': 'Papa Chola',
                'descripcion': 'Lote fresco',
                'cantidad_disponible': 4,
                'precio_unitario': 1.25,
                'unidad_medida': 'kg',
                'estado_publicacion': true,
                'fecha_estimada_cosecha': '2026-12-21',
                'categoria': {'nombre_categoria': 'Tubérculos'},
                'fase': {'nombre_fase': 'Venta directa'},
                'fotografias_producto': <Object>[],
              }),
              200,
              request: request,
              headers: const {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (last == 'agro_consultar_fecha_cosecha_publica') {
            if (missingRpc) {
              return http.Response(
                jsonEncode({'code': 'PGRST202', 'message': 'not found'}),
                404,
                request: request,
                headers: const {'content-type': 'application/json; charset=utf-8'},
              );
            }
            return http.Response(
              jsonEncode({'fecha_real_cosecha': '2026-12-20'}),
              200,
              request: request,
              headers: const {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(
            jsonEncode(<Object>[]),
            200,
            request: request,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(() {
        unawaited(client.dispose());
      });

      final repo = ProductsRepository(
        supabaseService: _TestSupabase(client, 'buyer-1'),
      );
      final loaded = await repo.getPublishedProduct('p-papa');
      expect(loaded, isNotNull);
      expect(loaded!.estimatedHarvestDate, DateTime(2026, 12, 21));
      expect(loaded.realHarvestDate, DateTime(2026, 12, 20));
      expect(calls, contains('agro_consultar_fecha_cosecha_publica'));

      missingRpc = true;
      final degraded = await repo.getPublishedProduct('p-papa');
      expect(degraded, isNotNull);
      expect(degraded!.realHarvestDate, isNull);
      expect(degraded.estimatedHarvestDate, DateTime(2026, 12, 21));
    },
  );

  testWidgets(
    'ProductDetailView muestra al comprador fecha estimada y cosecha real confirmada diferenciadas',
    (tester) async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode(<Object>[]),
            200,
            request: request,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      );
      addTearDown(() {
        unawaited(client.dispose());
      });
      final service = _TestSupabase(client, 'buyer-1');
      final commercial = AgriculturalProduct(
        id: 'p-papa',
        producerId: 'prod-1',
        categoryId: 1,
        phaseId: 2,
        name: 'Papa Chola',
        availableQuantity: 4,
        unitPrice: 1.0,
        unit: ProductUnit.kg,
        isPublished: true,
        categoryName: 'Tubérculos',
        phaseName: 'Venta directa',
        estimatedHarvestDate: DateTime(2026, 12, 21),
        realHarvestDate: DateTime(2026, 12, 20),
      );

      Future<void> pumpProduct(AgriculturalProduct prod) async {
        await tester.pumpWidget(
          MultiProvider(
            key: ValueKey(
              'wrap-${prod.id}-${prod.phaseId}-${prod.realHarvestDate?.toIso8601String()}',
            ),
            providers: [
              Provider<SupabaseService>.value(value: service),
              ChangeNotifierProvider<AuthViewModel>(
                create: (_) => _TestAuth(service),
              ),
              ChangeNotifierProvider<ProductsViewModel>(
                create: (_) => ProductsViewModel(
                  productsRepository: _FixedRepo(service, prod),
                ),
              ),
            ],
            child: MaterialApp(
              home: ProductDetailView(
                key: ValueKey(
                  '${prod.id}-${prod.phaseId}-${prod.realHarvestDate?.toIso8601String()}',
                ),
                productId: prod.id,
                preview: true,
                typesEnabled: true,
                organicEnabled: false,
                producerLocation: Future.value(null),
                producerAvatar: Future.value(null),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Detalles del lote'), 100,
          scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Detalles del lote'));
        await tester.pumpAndSettle();
      }

      await pumpProduct(commercial);
      expect(find.text('Fecha estimada de cosecha'), findsOneWidget);
      expect(find.text('21/12/2026'), findsOneWidget);
      expect(find.text('Cosecha real confirmada'), findsOneWidget);
      expect(find.text('20/12/2026'), findsOneWidget);
      expect(find.text('Confirmar cosecha real'), findsNothing);

      // Si no está confirmada o el lote es orgánico, no muestra fecha real ni estimada comercial.
      await pumpProduct(commercial.withRealHarvestDate(null));
      expect(find.text('Fecha estimada de cosecha'), findsOneWidget);
      expect(find.text('Cosecha real confirmada'), findsNothing);

      await pumpProduct(commercial.withOrganic(phaseId: 4));
      expect(find.text('Fecha estimada de cosecha'), findsNothing);
      expect(find.text('Cosecha real confirmada'), findsNothing);
    },
  );
}

class _FixedRepo extends ProductsRepository {
  _FixedRepo(SupabaseService service, this.product)
    : super(supabaseService: service);
  final AgriculturalProduct product;

  @override
  Future<AgriculturalProduct?> getPublishedProduct(String productId) async =>
      product;

  @override
  Future<AgriculturalProduct?> getProduct(String productId) async => product;
}

class _TestAuth extends AuthViewModel {
  _TestAuth(SupabaseService service)
    : super(
        supabaseService: service,
        profileRepository: ProfileRepository(supabaseService: service),
      );

  @override
  UserRole get selectedRole => UserRole.buyer;

  @override
  User? get currentUser => User.fromJson({
    'id': 'buyer-1',
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'aud': 'authenticated',
    'created_at': '2026-12-01T00:00:00Z',
  });
}

class _TestSupabase extends SupabaseService {
  _TestSupabase(this._client, this.accountId);
  final SupabaseClient _client;
  final String accountId;

  @override
  SupabaseClient get client => _client;

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  User? get currentUser => User.fromJson({
    'id': accountId,
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'aud': 'authenticated',
    'created_at': '2026-12-01T00:00:00Z',
  });
}
