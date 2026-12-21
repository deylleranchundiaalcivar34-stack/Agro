import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/chat/data/models/consultation_context.dart';
import 'package:proyecto_agro/features/chat/data/models/contact_request.dart';
import 'package:proyecto_agro/features/chat/data/repositories/chat_repository.dart';
import 'package:proyecto_agro/features/chat/data/repositories/contact_requests_repository.dart';
import 'package:proyecto_agro/features/products/data/models/organic_offer.dart';
import 'package:proyecto_agro/features/products/data/models/phase_proposal.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/repositories/organic_offers_repository.dart';
import 'package:proyecto_agro/features/products/data/repositories/products_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _TestSupabase extends SupabaseService {
  _TestSupabase(this._client, {this.userId = 'actor-1'});
  final SupabaseClient _client;
  String? userId;

  @override
  SupabaseClient get client => _client;

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  User? get currentUser => userId == null
      ? null
      : User(
          id: userId!,
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-12-01T00:00:00Z',
        );
}

class _MemoryStorage extends Fake implements SharedPreferencesAsync {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }
}

void main() {
  group('ORG-05 Grupo A — Flags y compatibilidad con producción', () {
    test(
      'mantiene AGRO_ORGANIC_OFFERS_ENABLED y AGRO_AGRICULTURAL_TYPES_ENABLED desactivados por defecto',
      () {
        expect(organicOffersEnabled, isFalse);
        expect(agriculturalTypesEnabled, isFalse);
      },
    );

    test(
      'no realiza llamadas RPC cuando el flag orgánico está desactivado',
      () async {
        final calls = <String>[];
        final client = SupabaseClient(
          'https://example.supabase.co',
          'fake-key',
          httpClient: MockClient((request) async {
            calls.add('${request.method} ${request.url.path}');
            return http.Response('{}', 500, request: request);
          }),
        );
        addTearDown(client.dispose);

        final supabase = _TestSupabase(client, userId: 'user-1');
        final storage = _MemoryStorage();
        final repo = OrganicOffersRepository(
          supabaseService: supabase,
          storage: storage,
        );
        final contactRepo = ContactRequestsRepository(
          supabaseService: supabase,
          storage: storage,
        );

        final productsRepo = ProductsRepository(supabaseService: supabase);
        expect(productsRepo.organicOffers.isEnabled, isFalse);
        expect(await productsRepo.organicOffers.listOffers(), isEmpty);
        expect(repo.isEnabled, isFalse);
        expect(contactRepo.isOrganicEnabled, isFalse);
        expect(await repo.listOffers(), isEmpty);
        expect(await repo.readMyAvailability('prod-1'), isNull);
        expect(await contactRepo.readOrganicContext('sol-1'), isNull);

        await expectLater(
          repo.offer(productId: 'prod-1', revision: 0),
          throwsA(
            isA<OrganicOfferException>().having(
              (e) => e.kind,
              'kind',
              OrganicErrorKind.unavailable,
            ),
          ),
        );
        await expectLater(
          repo.withdraw(productId: 'prod-1', revision: 1),
          throwsA(isA<OrganicOfferException>()),
        );
        await expectLater(
          repo.reconcileHistorical(
            productId: 'prod-1',
            revision: 0,
            quantity: 3,
          ),
          throwsA(isA<OrganicOfferException>()),
        );
        await expectLater(
          contactRepo.createOrganicWithRetry(
            productId: 'prod-1',
            quantity: 2,
            initialMessage: 'Consulta orgánica',
          ),
          throwsA(
            isA<OrganicOfferException>().having(
              (e) => e.kind,
              'kind',
              OrganicErrorKind.unavailable,
            ),
          ),
        );

        expect(calls, isEmpty);
        expect(storage.values, isEmpty);
      },
    );
  });

  group('ORG-05 Grupo A — Deserialización de modelos y contextos', () {
    test(
      'deserializa OrganicOffer con solo los 6 campos públicos y OrganicAvailability',
      () {
        final offer = OrganicOffer.fromMap({
          'id_producto': 'p-org-1',
          'nombre': 'Compost de fruta',
          'fotografia': 'https://res.cloudinary.com/demo/image/upload/v1/a.jpg',
          'cantidad': 12.5,
          'unidad': 'kg',
          'zona': 'Ambato, Tungurahua',
          // Campos extra hipotéticos no deben almacenarse ni exponerse en el modelo.
          'precio_unitario': 99.9,
          'latitud': -1.25,
          'id_productor': 'owner-secret',
        });

        expect(offer.productId, 'p-org-1');
        expect(offer.name, 'Compost de fruta');
        expect(offer.photoUrl, contains('cloudinary.com'));
        expect(offer.quantity, 12.5);
        expect(offer.unit, ProductUnit.kg);
        expect(offer.quantityWithUnit, '12,5 kg');
        expect(offer.displayZone, 'Ambato, Tungurahua');

        final availability = OrganicAvailability.fromMap({
          'id_producto': 'p-org-1',
          'unidad': 'lb',
          'disponible': 5,
          'registrada': 5,
          'origen': 'destino_organico',
          'id_movimiento': 42,
          'motivo': null,
          'revision': 2,
          'activa': true,
          'visible': true,
        });

        expect(availability.productId, 'p-org-1');
        expect(availability.unit, ProductUnit.lb);
        expect(availability.available, 5);
        expect(availability.registered, 5);
        expect(availability.origin, OrganicAvailabilityOrigin.destinoOrganico);
        expect(availability.movementId, 42);
        expect(availability.reason, isNull);
        expect(availability.revision, 2);
        expect(availability.isOffered, isTrue);
        expect(availability.visible, isTrue);
        expect(availability.canWithdraw, isTrue);
        expect(availability.canOffer, isFalse);

        final needsReconcile = OrganicAvailability.fromMap({
          'id_producto': 'p-hist',
          'unidad': 'lb',
          'disponible': null,
          'registrada': 5,
          'origen': null,
          'id_movimiento': null,
          'motivo': 'requiere_conciliacion',
          'revision': 0,
          'activa': false,
          'visible': false,
        });
        expect(needsReconcile.requiresReconciliation, isTrue);
        expect(needsReconcile.canOffer, isFalse);
        expect(needsReconcile.availableWithUnit, 'Sin acreditar');
      },
    );

    test(
      'deserializa los 14 campos de agro_contexto_consulta y protege permisos orgánicos y desconocidos',
      () {
        final organicCtx = ConsultationContext.fromMap({
          'id_solicitud': 'sol-1',
          'id_conversacion': 'conv-1',
          'id_producto': 'prod-1',
          'contexto': 'organico',
          'ciclo_organico': 2,
          'estado_solicitud': 'aceptada',
          'producto_nombre': 'Residuo de papa',
          'unidad': 'kg',
          'cantidad_solicitada': 4,
          'oferta_disponible': true,
          'disponible_organico': 10,
          'puede_escribir': true,
          'permite_operaciones_comerciales': false,
          'permite_entrega_organica': true,
        });

        expect(organicCtx.requestId, 'sol-1');
        expect(organicCtx.conversationId, 'conv-1');
        expect(organicCtx.productId, 'prod-1');
        expect(organicCtx.contextType, ConsultationContextType.organic);
        expect(organicCtx.organicCycle, 2);
        expect(organicCtx.isAccepted, isTrue);
        expect(organicCtx.productName, 'Residuo de papa');
        expect(organicCtx.unit, ProductUnit.kg);
        expect(organicCtx.requestedQuantity, 4);
        expect(organicCtx.offerAvailable, isTrue);
        expect(organicCtx.availableOrganic, 10);
        expect(organicCtx.canWrite, isTrue);
        expect(organicCtx.allowsCommercialOperations, isFalse);
        expect(organicCtx.allowsOrganicDelivery, isTrue);

        final withdrawnCtx = ConsultationContext.fromMap({
          'id_solicitud': 'sol-1',
          'id_conversacion': 'conv-1',
          'id_producto': 'prod-1',
          'contexto': 'organico',
          'ciclo_organico': 2,
          'estado_solicitud': 'aceptada',
          'producto_nombre': 'Residuo de papa',
          'unidad': 'kg',
          'cantidad_solicitada': 4,
          'oferta_disponible': false,
          'disponible_organico': null,
          'puede_escribir': true,
          'permite_operaciones_comerciales': false,
          'permite_entrega_organica': false,
        });
        expect(withdrawnCtx.isOfferWithdrawnOrUnavailable, isTrue);
        expect(withdrawnCtx.canWrite, isTrue);
        expect(withdrawnCtx.allowsCommercialOperations, isFalse);
        expect(withdrawnCtx.allowsOrganicDelivery, isFalse);

        // Un contexto desconocido nunca habilita comercio ni entregas aunque algún campo booleano sea true.
        final unknownCtx = ConsultationContext.fromMap({
          'id_solicitud': 'sol-x',
          'id_conversacion': 'conv-1',
          'id_producto': 'prod-1',
          'contexto': 'futuro_v2',
          'ciclo_organico': null,
          'estado_solicitud': 'aceptada',
          'producto_nombre': 'Desconocido',
          'unidad': 'unidad',
          'cantidad_solicitada': 1,
          'oferta_disponible': true,
          'disponible_organico': 5,
          'puede_escribir': true,
          'permite_operaciones_comerciales': true,
          'permite_entrega_organica': true,
        });
        expect(unknownCtx.isUnknownContext, isTrue);
        expect(unknownCtx.allowsCommercialOperations, isFalse);
        expect(unknownCtx.allowsOrganicDelivery, isFalse);
      },
    );

    test(
      'conserva solicitudes históricas sin columna contexto como comerciales y bloquea contextos desconocidos',
      () {
        final historical = ContactRequest.fromMap({
          'id_solicitud': 'sol-hist',
          'id_conversacion': 'conv-1',
          'id_producto': 'p-com',
          'id_comprador': 'buyer-1',
          'id_destinatario': 'prod-owner',
          'producto_nombre_contacto': 'Mora',
          'unidad_contacto': 'kg',
          'cantidad_solicitada': 3,
          'mensaje_inicial': 'Consulta histórica',
          'estado_solicitud': 'aceptada',
          'created_at': '2026-12-01T10:00:00Z',
        });
        expect(historical.isCommercial, isTrue);
        expect(historical.isOrganic, isFalse);
        expect(historical.allowsCommercialOperations, isTrue);

        final organic = ContactRequest.fromMap({
          'id_solicitud': 'sol-org',
          'id_conversacion': 'conv-1',
          'id_producto': 'p-org',
          'id_comprador': 'buyer-1',
          'id_destinatario': 'prod-owner',
          'producto_nombre_contacto': 'Resto vegetal',
          'unidad_contacto': 'kg',
          'cantidad_solicitada': 2,
          'mensaje_inicial': 'Consulta orgánica',
          'estado_solicitud': 'pendiente',
          'contexto': 'organico',
          'ciclo_organico': 1,
          'created_at': '2026-12-18T10:00:00Z',
        });
        expect(organic.isOrganic, isTrue);
        expect(organic.organicCycle, 1);
        expect(organic.allowsCommercialOperations, isFalse);

        final unknown = ContactRequest.fromMap({
          'id_solicitud': 'sol-unk',
          'id_conversacion': 'conv-1',
          'id_producto': 'p-unk',
          'id_comprador': 'buyer-1',
          'id_destinatario': 'prod-owner',
          'producto_nombre_contacto': 'Otro',
          'unidad_contacto': 'unidad',
          'cantidad_solicitada': 1,
          'mensaje_inicial': 'Mensaje',
          'estado_solicitud': 'aceptada',
          'contexto': 'contexto_nuevo',
          'created_at': '2026-12-18T10:00:00Z',
        });
        expect(unknown.isUnknownContext, isTrue);
        expect(unknown.allowsCommercialOperations, isFalse);

        final organicMsg = ContactRequest.buildOrganicInitialMessage(
          productName: 'Pulpa',
          quantity: 4,
          unit: 'kg',
        );
        expect(organicMsg.toLowerCase(), isNot(contains('precio')));
      },
    );
  });

  group('ORG-05 Grupo A — RPC, idempotencia y tratamiento de errores', () {
    test(
      'construye parámetros RPC exactos, no envía id_productor y no llama operaciones comerciales',
      () async {
        final rpcCalls = <(String, Map<String, dynamic>)>[];
        final client = SupabaseClient(
          'https://example.supabase.co',
          'fake-key',
          httpClient: MockClient((request) async {
            final path = request.url.path;
            if (path.contains('/rpc/')) {
              final rpcName = path.split('/rpc/').last;
              final params = jsonDecode(request.body) as Map<String, dynamic>;
              rpcCalls.add((rpcName, params));
              switch (rpcName) {
                case 'agro_listar_ofertas_organicas':
                  return http.Response(
                    jsonEncode([
                      {
                        'id_producto': 'prod-org-1',
                        'nombre': 'Bagazo de caña',
                        'fotografia': null,
                        'cantidad': 15,
                        'unidad': 'kg',
                        'zona': 'Latacunga, Cotopaxi',
                      },
                    ]),
                    200,
                    request: request,
                  );
                case 'agro_consultar_mi_disponibilidad_organica':
                case 'agro_conciliar_organico_historico':
                case 'agro_ofrecer_organico':
                case 'agro_retirar_oferta_organica':
                  return http.Response(
                    jsonEncode({
                      'id_producto': params['p_producto'],
                      'unidad': 'kg',
                      'disponible': 15,
                      'registrada': 15,
                      'origen': 'destino_organico',
                      'id_movimiento': 10,
                      'motivo': null,
                      'revision': (params['p_revision'] as int? ?? 0) + 1,
                      'activa': rpcName == 'agro_ofrecer_organico',
                      'visible': rpcName == 'agro_ofrecer_organico',
                    }),
                    200,
                    request: request,
                  );
                case 'agro_consultar_oferta_organica':
                  return http.Response(
                    jsonEncode('conv-org-1'),
                    200,
                    request: request,
                  );
                case 'agro_contexto_consulta':
                  return http.Response(
                    jsonEncode({
                      'id_solicitud': params['p_solicitud'],
                      'id_conversacion': 'conv-org-1',
                      'id_producto': 'prod-org-1',
                      'contexto': 'organico',
                      'ciclo_organico': 0,
                      'estado_solicitud': 'aceptada',
                      'producto_nombre': 'Bagazo de caña',
                      'unidad': 'kg',
                      'cantidad_solicitada': 3,
                      'oferta_disponible': true,
                      'disponible_organico': 15,
                      'puede_escribir': true,
                      'permite_operaciones_comerciales': false,
                      'permite_entrega_organica': true,
                    }),
                    200,
                    request: request,
                  );
              }
            }
            if (path.endsWith('/chat03_tarjetas_solicitud')) {
              final sent = rpcCalls.lastWhere(
                (call) => call.$1 == 'agro_consultar_oferta_organica',
              );
              return http.Response(
                jsonEncode({
                  'id_solicitud': sent.$2['p_solicitud'],
                  'id_conversacion': 'conv-org-1',
                  'id_producto': 'prod-org-1',
                  'id_comprador': 'buyer-1',
                  'id_destinatario': 'producer-9',
                  'producto_nombre_contacto': 'Bagazo de caña',
                  'unidad_contacto': 'kg',
                  'cantidad_solicitada': 3,
                  'mensaje_inicial': 'Necesito 3 kg',
                  'estado_solicitud': 'pendiente',
                  'contexto': 'organico',
                  'created_at': '2026-12-18T12:00:00Z',
                }),
                200,
                request: request,
              );
            }
            if (path.endsWith('/functions/v1/send-push')) {
              return http.Response('{}', 200, request: request);
            }
            return http.Response('[]', 200, request: request);
          }),
        );
        addTearDown(client.dispose);

        final supabase = _TestSupabase(client, userId: 'buyer-1');
        final storage = _MemoryStorage();
        final repo = OrganicOffersRepository(
          supabaseService: supabase,
          storage: storage,
          enabledOverride: true,
        );
        final contactRepo = ContactRequestsRepository(
          supabaseService: supabase,
          storage: storage,
          organicEnabled: true,
        );

        final offers = await repo.listOffers(afterProductId: null, limit: 10);
        expect(offers, hasLength(1));
        expect(offers.single.productId, 'prod-org-1');

        final avail = await repo.readMyAvailability('prod-org-1');
        expect(avail?.available, 15);

        await repo.reconcileHistorical(
          productId: 'prod-org-1',
          revision: 0,
          quantity: 15,
        );
        final offered = await repo.offer(productId: 'prod-org-1', revision: 1);
        expect(offered.active, isTrue);

        final withdrawn = await repo.withdraw(
          productId: 'prod-org-1',
          revision: 2,
        );
        expect(withdrawn.active, isFalse);

        final card = await contactRepo.createOrganicWithRetry(
          productId: 'prod-org-1',
          quantity: 3,
          initialMessage: 'Necesito 3 kg',
        );
        expect(card.isOrganic, isTrue);
        expect(card.chatId, 'conv-org-1');

        final ctx = await contactRepo.readOrganicContext(card.id);
        expect(ctx?.isOrganic, isTrue);
        expect(ctx?.allowsCommercialOperations, isFalse);
        expect(ctx?.allowsOrganicDelivery, isTrue);

        // Verifica parámetros exactos y ausencia de id_productor y operaciones comerciales.
        final offerCall = rpcCalls.firstWhere(
          (call) => call.$1 == 'agro_consultar_oferta_organica',
        );
        expect(
          offerCall.$2.keys.toSet(),
          equals({'p_solicitud', 'p_producto', 'p_cantidad', 'p_mensaje'}),
        );
        expect(offerCall.$2.containsKey('p_productor'), isFalse);
        expect(offerCall.$2.containsKey('id_productor'), isFalse);

        const forbiddenCommercialRpcs = {
          'neg01_operar',
          'comp01_operar',
          'agro_confirmar_pedido',
          'agro_operar_pedido',
          'agro_registrar_venta_externa',
          'agro_ajustar_inventario_libre',
        };
        expect(
          rpcCalls.map((c) => c.$1).where(forbiddenCommercialRpcs.contains),
          isEmpty,
        );
      },
    );

    // Simular el control remoto antes y después de una respuesta incierta.
    for (final chat in [false, true]) {
      test('ORG-03 conserva solo claves inciertas (consulta: $chat)', () async {
        final storage = _MemoryStorage();
        final ids = <String>[];
        var mode = 'desactivado';
        final client = SupabaseClient(
          'https://example.supabase.co',
          'fake-key',
          httpClient: MockClient((request) async {
            if (request.url.path.contains('/functions/')) {
              return http.Response('{}', 200, request: request);
            }
            if (request.url.path.contains('/rpc/')) {
              final params = jsonDecode(request.body) as Map<String, dynamic>;
              ids.add(params[chat ? 'p_solicitud' : 'p_clave'] as String);
              if (mode == 'red') throw const SocketException('Sin conexión');
              if (mode == 'incierto') {
                // Chat ya creado con lectura fallida o respuesta de oferta inválida.
                return http.Response(
                  jsonEncode(chat ? 'sala' : <String, dynamic>{}),
                  200,
                  request: request,
                );
              }
            }
            return http.Response(
              jsonEncode({
                'code': '55000',
                'details': 'ORG03_DESHABILITADA',
                'message': 'Control apagado',
              }),
              400,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        addTearDown(client.dispose);
        final supabase = _TestSupabase(client);
        Future<Object> submit() async {
          if (chat) {
            return ContactRequestsRepository(
              supabaseService: supabase,
              storage: storage,
              organicEnabled: true,
            ).createOrganicWithRetry(
              productId: 'lote',
              quantity: 1,
              initialMessage: 'Compost',
            );
          }
          return OrganicOffersRepository(
            supabaseService: supabase,
            storage: storage,
            enabledOverride: true,
          ).offer(productId: 'lote', revision: 0);
        }

        final disabled = throwsA(
          isA<OrganicOfferException>().having(
            (e) => e.isUnavailable, 'desactivado', isTrue,
          ),
        );
        await expectLater(submit(), disabled);
        expect(storage.values, isEmpty);
        expect(ids, hasLength(1));
        for (final scenario in ['red', 'incierto']) {
          // Cada escenario empieza con una intención nueva y recupera el diario.
          storage.values.clear();
          mode = scenario;
          final kind = scenario == 'red'
              ? OrganicErrorKind.network
              : chat
              ? OrganicErrorKind.unavailable
              : OrganicErrorKind.unknown;
          await expectLater(
            submit(),
            throwsA(isA<OrganicOfferException>().having((e) => e.kind, 'tipo', kind)),
          );
          final pending = storage.values.values.single;
          expect(pending, ids.last);
          expect(pending, isNot(ids.first));
          mode = 'desactivado';
          await expectLater(submit(), disabled);
          expect(ids.last, pending);
          expect(storage.values.values.single, pending);
        }
        expect(ids, hasLength(5));
      });
    }

    test(
      'conserva exactamente el mismo UUID en reintentos ante fallos de conexión en oferta y consulta',
      () async {
        var org03Attempts = 0;
        var org04Attempts = 0;
        final sentKeysOrg03 = <String>[];
        final sentRequestIdsOrg04 = <String>[];

        final client = SupabaseClient(
          'https://example.supabase.co',
          'fake-key',
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith('/rpc/agro_ofrecer_organico')) {
              org03Attempts++;
              final params = jsonDecode(request.body) as Map<String, dynamic>;
              sentKeysOrg03.add(params['p_clave'] as String);
              if (org03Attempts == 1) {
                throw const SocketException('Sin conexión');
              }
              return http.Response(
                jsonEncode({
                  'id_producto': 'prod-1',
                  'unidad': 'kg',
                  'disponible': 5,
                  'registrada': 5,
                  'origen': 'destino_organico',
                  'id_movimiento': 1,
                  'motivo': null,
                  'revision': 1,
                  'activa': true,
                  'visible': true,
                }),
                200,
                request: request,
              );
            }
            if (request.url.path.endsWith('/rpc/agro_consultar_oferta_organica')) {
              org04Attempts++;
              final params = jsonDecode(request.body) as Map<String, dynamic>;
              sentRequestIdsOrg04.add(params['p_solicitud'] as String);
              if (org04Attempts == 1) {
                throw TimeoutException('Tiempo agotado');
              }
              return http.Response(jsonEncode('conv-9'), 200, request: request);
            }
            if (request.url.path.endsWith('/chat03_tarjetas_solicitud')) {
              return http.Response(
                jsonEncode({
                  'id_solicitud': sentRequestIdsOrg04.last,
                  'id_conversacion': 'conv-9',
                  'id_producto': 'prod-1',
                  'id_comprador': 'buyer-1',
                  'id_destinatario': 'prod-owner',
                  'producto_nombre_contacto': 'Aborgánico',
                  'unidad_contacto': 'kg',
                  'cantidad_solicitada': 2,
                  'mensaje_inicial': 'Mensaje orgánico',
                  'estado_solicitud': 'pendiente',
                  'contexto': 'organico',
                  'created_at': '2026-12-18T12:00:00Z',
                }),
                200,
                request: request,
              );
            }
            return http.Response('{}', 200, request: request);
          }),
        );
        addTearDown(client.dispose);

        final supabase = _TestSupabase(client, userId: 'buyer-1');
        final storage = _MemoryStorage();
        final repo = OrganicOffersRepository(
          supabaseService: supabase,
          storage: storage,
          enabledOverride: true,
        );
        final contactRepo = ContactRequestsRepository(
          supabaseService: supabase,
          storage: storage,
          organicEnabled: true,
        );

        await expectLater(
          repo.offer(productId: 'prod-1', revision: 0),
          throwsA(
            isA<OrganicOfferException>()
                .having((e) => e.kind, 'kind', OrganicErrorKind.network)
                .having((e) => e.preserveRetryKey, 'preserveRetryKey', isTrue),
          ),
        );
        // La clave sigue guardada para el reintento.
        expect(storage.values.keys, isNotEmpty);

        final confirmedOffer = await repo.offer(
          productId: 'prod-1',
          revision: 0,
        );
        expect(confirmedOffer.active, isTrue);
        expect(sentKeysOrg03, hasLength(2));
        expect(sentKeysOrg03[0], sentKeysOrg03[1]);

        await expectLater(
          contactRepo.createOrganicWithRetry(
            productId: 'prod-1',
            quantity: 2,
            initialMessage: 'Mensaje orgánico',
          ),
          throwsA(
            isA<OrganicOfferException>()
                .having((e) => e.kind, 'kind', OrganicErrorKind.network)
                .having((e) => e.preserveRetryKey, 'preserveRetryKey', isTrue),
          ),
        );
        final confirmedReq = await contactRepo.createOrganicWithRetry(
          productId: 'prod-1',
          quantity: 2,
          initialMessage: 'Mensaje orgánico',
        );
        expect(sentRequestIdsOrg04, hasLength(2));
        expect(sentRequestIdsOrg04[0], sentRequestIdsOrg04[1]);
        expect(confirmedReq.id, sentRequestIdsOrg04[0]);
        expect(storage.values, isEmpty);
      },
    );

    test(
      'distingue errores de RPC no instalada, autorización, ciclo duplicado, validación y conflicto de revisión',
      () async {
        Future<void> expectError({
          required String sqlCode,
          required String message,
          required OrganicErrorKind expectedKind,
        }) async {
          final client = SupabaseClient(
            'https://example.supabase.co',
            'fake-key',
            httpClient: MockClient((request) async {
              return http.Response(
                jsonEncode({'code': sqlCode, 'message': message}),
                sqlCode == 'PGRST202' ? 404 : 400,
                request: request,
              );
            }),
          );
          addTearDown(client.dispose);
          final supabase = _TestSupabase(client, userId: 'actor-1');
          final storage = _MemoryStorage();
          final repo = OrganicOffersRepository(
            supabaseService: supabase,
            storage: storage,
            enabledOverride: true,
          );
          final contactRepo = ContactRequestsRepository(
            supabaseService: supabase,
            storage: storage,
            organicEnabled: true,
          );

          await expectLater(
            repo.offer(productId: 'prod-1', revision: 0),
            throwsA(
              isA<OrganicOfferException>().having(
                (e) => e.kind,
                'kind',
                expectedKind,
              ),
            ),
          );
          await expectLater(
            contactRepo.createOrganicWithRetry(
              productId: 'prod-1',
              quantity: 1,
              initialMessage: 'Consulta',
            ),
            throwsA(
              isA<OrganicOfferException>().having(
                (e) => e.kind,
                'kind',
                expectedKind,
              ),
            ),
          );
          // Ante errores definitivos del servidor no se retiene clave obsoleta.
          expect(storage.values, isEmpty);
        }

        await expectError(
          sqlCode: 'PGRST202',
          message: 'Could not find function',
          expectedKind: OrganicErrorKind.unavailable,
        );
        await expectError(
          sqlCode: '42883',
          message: 'function does not exist',
          expectedKind: OrganicErrorKind.unavailable,
        );
        await expectError(
          sqlCode: '42501',
          message: 'Oferta no disponible',
          expectedKind: OrganicErrorKind.unauthorized,
        );
        await expectError(
          sqlCode: '23505',
          message: 'duplicate key value violates unique constraint',
          expectedKind: OrganicErrorKind.duplicateCycle,
        );
        await expectError(
          sqlCode: '23514',
          message: 'Cantidad orgánica inválida',
          expectedKind: OrganicErrorKind.validation,
        );
        await expectError(
          sqlCode: '40001',
          message: 'Actualizar disponibilidad',
          expectedKind: OrganicErrorKind.revisionConflict,
        );
      },
    );

    test(
      'unifica contexto de conversaciones mixtas y orgánicas sin alterar contadores ni vistas previas comerciales',
      () async {
        final client = SupabaseClient(
          'https://example.supabase.co',
          'fake-key',
          httpClient: MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/conversaciones_privadas')) {
              return http.Response(
                jsonEncode([
                  {
                    'id_conversacion': 'conv-mixta',
                    'usuario_menor': 'ana',
                    'usuario_mayor': 'beto',
                    'creada_en': '2026-12-01T10:00:00Z',
                    'habilitada_en': '2026-12-01T11:00:00Z',
                    'conversaciones_chats_historicos': [],
                  },
                  {
                    'id_conversacion': 'conv-org',
                    'usuario_menor': 'ana',
                    'usuario_mayor': 'carlos',
                    'creada_en': '2026-12-18T10:00:00Z',
                    'habilitada_en': null,
                    'conversaciones_chats_historicos': [],
                  },
                ]),
                200,
                request: request,
              );
            }
            if (path.endsWith('/chat03_tarjetas_solicitud')) {
              final convId = request.url.queryParameters['id_conversacion'];
              if (convId == 'eq.conv-mixta') {
                return http.Response(
                  jsonEncode([
                    {
                      'id_solicitud': 's-com',
                      'id_conversacion': 'conv-mixta',
                      'id_producto': 'p-com',
                      'id_comprador': 'ana',
                      'id_destinatario': 'beto',
                      'producto_nombre_contacto': 'Tomate',
                      'unidad_contacto': 'kg',
                      'cantidad_solicitada': 2,
                      'mensaje_inicial': 'Compra',
                      'estado_solicitud': 'aceptada',
                      'created_at': '2026-12-01T10:00:00Z',
                      'responded_at': '2026-12-01T11:00:00Z',
                    },
                    {
                      'id_solicitud': 's-org-1',
                      'id_conversacion': 'conv-mixta',
                      'id_producto': 'p-org',
                      'id_comprador': 'ana',
                      'id_destinatario': 'beto',
                      'producto_nombre_contacto': 'Resto vegetal',
                      'unidad_contacto': 'kg',
                      'cantidad_solicitada': 4,
                      'mensaje_inicial': 'Orgánico',
                      'estado_solicitud': 'pendiente',
                      'contexto': 'organico',
                      'created_at': '2026-12-18T10:00:00Z',
                    },
                  ]),
                  200,
                  request: request,
                );
              }
              return http.Response(
                jsonEncode([
                  {
                    'id_solicitud': 's-org-2',
                    'id_conversacion': 'conv-org',
                    'id_producto': 'p-org-2',
                    'id_comprador': 'carlos',
                    'id_destinatario': 'ana',
                    'producto_nombre_contacto': 'Pulpa de café',
                    'unidad_contacto': 'lb',
                    'cantidad_solicitada': 5,
                    'mensaje_inicial': 'Retiro orgánico',
                    'estado_solicitud': 'pendiente',
                    'contexto': 'organico',
                    'created_at': '2026-12-18T11:00:00Z',
                  },
                ]),
                200,
                request: request,
              );
            }
            if (path.endsWith('/perfiles_contacto_publicos')) {
              return http.Response(
                jsonEncode([
                  {'id_usuario': 'beto', 'nombre_publico': 'Beto'},
                  {'id_usuario': 'carlos', 'nombre_publico': 'Carlos'},
                ]),
                200,
                request: request,
              );
            }
            return http.Response('[]', 200, request: request);
          }),
        );
        addTearDown(client.dispose);

        final repo = ChatRepository(supabaseService: _TestSupabase(client, userId: 'ana'));
        final chats = await repo.listMine();

        final mixta = chats.firstWhere((c) => c.id == 'conv-mixta');
        expect(mixta.unified?.hasMixedContexts, isTrue);
        expect(mixta.unified?.isOrganicOnly, isFalse);
        expect(mixta.unified?.allowsCommercialOperations, isTrue);
        expect(mixta.lastMessagePreview, contains('Consulta orgánica'));

        final soloOrganica = chats.firstWhere((c) => c.id == 'conv-org');
        expect(soloOrganica.unified?.isOrganicOnly, isTrue);
        expect(soloOrganica.unified?.allowsCommercialOperations, isFalse);
        expect(soloOrganica.unified?.pending, 1);
      },
    );
  });
}
