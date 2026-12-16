import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/chat/data/models/unified_chat.dart'
    show comp01Enabled;
import 'package:proyecto_agro/features/chat/presentation/widgets/commercial_chat_panel.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/direct_purchase.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/services/direct_purchase_pending_native.dart';
import 'package:proyecto_agro/features/products/data/services/direct_purchase_service.dart';
import 'package:proyecto_agro/features/products/data/services/direct_purchase_slot.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/direct_purchase_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/direct_purchase_view.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/direct_purchase_entry.dart';

const _buyer = '10000000-0000-0000-0000-000000000001';
const _product = '10000000-0000-0000-0000-000000000002';
const _seller = '10000000-0000-0000-0000-000000000003';
const _chat = '10000000-0000-0000-0000-000000000004';
const _key = '10000000-0000-0000-0000-000000000005';
const _proposal = '10000000-0000-0000-0000-000000000006';
const _negotiation = '10000000-0000-0000-0000-000000000007';

AgriculturalProduct _lot({
  double price = 2.01,
  double stock = 5,
  bool published = true,
  String phase = 'Venta directa',
  ProductUnit unit = ProductUnit.kg,
  String seller = _seller,
}) => AgriculturalProduct(
  id: _product,
  producerId: seller,
  categoryId: 1,
  phaseId: 1,
  name: 'Tomate',
  availableQuantity: stock,
  unitPrice: price,
  isPublished: published,
  categoryName: 'Hortalizas',
  phaseName: phase,
  unit: unit,
);

const _receiptMap = {
  'id_negociacion': _negotiation,
  'id_propuesta': _proposal,
  'version': 1,
  'estado': 'pendiente',
};

CommercialNegotiation _detail({String price = '2.01', String total = '2.51'}) =>
    CommercialNegotiation.fromMap({
      'id_negociacion': _negotiation,
      'id_chat': _chat,
      'id_producto': _product,
      'origen': 'precio_publicado',
      'estado': 'pendiente',
      'propuestas': [
        {
          'id_propuesta': _proposal,
          'version': 1,
          'unidad': 'kg',
          'cantidad': '1.25',
          'precio_unitario': price,
          'total': total,
          'moneda': 'USD',
          'estado': 'pendiente',
        },
      ],
    });

CommercialReceipt _receipt() => CommercialReceipt.fromMap(_receiptMap);

// El diario de prueba observa los efectos antes de permitir el transporte.
class _Slot implements DirectPurchaseSlot {
  DirectPurchaseAttempt? current;
  bool failSave = false;

  @override
  Future<DirectPurchaseAttempt?> read() async => current;

  @override
  Future<void> save(DirectPurchaseAttempt attempt) async {
    if (failSave || current != null) throw StateError('No se pudo guardar');
    current = attempt;
  }

  @override
  Future<void> remove(String key) async {
    expect(current?.key, key);
    current = null;
  }
}

DirectPurchaseViewModel _model({
  required DirectPurchaseSlot slot,
  Future<AgriculturalProduct?> Function()? lot,
  Future<PurchaseContact> Function()? contact,
  Future<CommercialReceipt> Function(DirectPurchaseAttempt)? submit,
  Future<CommercialReceiptCheck> Function(DirectPurchaseAttempt)? receiptCheck,
  Future<CommercialNegotiation> Function(String)? detail,
  bool Function()? active,
  bool enabled = true,
}) => DirectPurchaseViewModel(
  account: _buyer,
  productId: _product,
  slot: slot,
  enabled: enabled,
  readProduct: lot ?? () async => _lot(),
  readContact: contact ?? () async => const PurchaseContact(chatId: _chat),
  readProducer: (_) async => 'María',
  send: submit ?? (_) async => _receipt(),
  checkReceipt: receiptCheck,
  readNegotiation: detail ?? (_) async => _detail(),
  sessionActive: active ?? () => true,
  newKey: () => _key,
);

class _Auth extends ChangeNotifier implements AuthViewModel {
  String account = _buyer;
  @override
  bool get isAdminProducerMode => false;

  @override
  bool get isVerifiedAdministrator => false;
  @override
  UserRole get selectedRole => UserRole.buyer;
  @override
  User get currentUser => User(
    id: account,
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '',
  );
  void switchAccount(String value) {
    account = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(Widget page, _Auth auth) =>
    ChangeNotifierProvider<AuthViewModel>.value(
      value: auth,
      child: MaterialApp(home: page),
    );

class _NoLegacyNetwork extends SupabaseService {
  @override
  SupabaseClient get client =>
      throw StateError('El contrato legado no debe consultar la red.');
}

void main() {
  test(
    'la app bloquea escritor y recibo legados sin alterar el intento',
    () async {
      final attempt = DirectPurchaseAttempt(
        account: _buyer,
        productId: _product,
        productName: 'Tomate',
        chatId: _chat,
        key: _key,
        quantity: '1.25',
        unit: ProductUnit.kg,
        expectedPrice: '2.0100',
        observation: '',
        reviewedPhase: 'venta directa',
      );
      final slot = _Slot();
      await slot.save(attempt);
      final service = DirectPurchaseService(_NoLegacyNetwork());
      await expectLater(
        service.submit(attempt),
        throwsA(isA<PurchaseFailure>()),
      );
      await expectLater(
        service.checkReceipt(attempt),
        throwsA(isA<PurchaseFailure>()),
      );
      expect(await slot.read(), same(attempt));
    },
  );

  test(
    'un recibo legado confirmado se recupera sin invocar el escritor',
    () async {
      final slot = _Slot();
      final original =
          DirectPurchaseAttempt(
              account: _buyer,
              productId: _product,
              productName: 'Tomate',
              chatId: _chat,
              key: _key,
              quantity: '1.25',
              unit: ProductUnit.kg,
              expectedPrice: '2.0100',
              observation: '',
              reviewedPhase: 'venta directa',
            ).toMap()
            ..remove('accion')
            ..remove('contrato');
      await slot.save(DirectPurchaseAttempt.fromMap(original));
      final rpcs = <String>[];
      final service = DirectPurchaseService.withRpc((rpc, args) async {
        rpcs.add(rpc);
        expect(args['p_clave'], _key);
        expect(args['p_chat'], _chat);
        return {'estado': 'confirmado', 'recibo': _receiptMap};
      });
      final model = _model(
        slot: slot,
        receiptCheck: service.checkReceipt,
        submit: (_) async => fail('La recuperación de recibo no escribe'),
      );
      addTearDown(model.dispose);
      await model.load();
      expect(model.pending?.usesV2, false);
      expect(rpcs, isEmpty);
      await model.recover();
      expect(rpcs, ['agro_consultar_recibo_comercial']);
      expect(model.proposal?.price, '2.01');
      expect(slot.current, isNull);
    },
  );

  test(
    'ausencia o conflicto de recibo legado conserva el intento sin migrarlo',
    () async {
      for (final status in [
        CommercialReceiptStatus.absent,
        CommercialReceiptStatus.conflict,
      ]) {
        final slot = _Slot();
        await slot.save(
          const DirectPurchaseAttempt(
            account: _buyer,
            productId: _product,
            productName: 'Tomate',
            chatId: _chat,
            key: _key,
            quantity: '1.25',
            unit: ProductUnit.kg,
            expectedPrice: '2.0100',
            observation: '',
            reviewedPhase: 'venta directa',
            usesV2: false,
          ),
        );
        final model = _model(
          slot: slot,
          receiptCheck: (_) async => CommercialReceiptCheck(status),
          submit: (_) async => fail('No se reenvía un contrato legado'),
        );
        await model.load();
        await model.recover();
        expect(model.pending?.key, _key);
        expect(slot.current?.usesV2, false);
        expect(model.error, contains('conserv'));
        model.dispose();
      }
    },
  );

  test('un intento V2 reintenta con el UUID original después de consultar ausencia', () async {
    final slot = _Slot();
    await slot.save(
      const DirectPurchaseAttempt(
        account: _buyer,
        productId: _product,
        productName: 'Tomate',
        chatId: _chat,
        key: _key,
        quantity: '1.25',
        unit: ProductUnit.kg,
        expectedPrice: '2.0100',
        observation: '',
        reviewedPhase: 'venta directa',
      ),
    );
    final steps = <String>[];
    final model = _model(
      slot: slot,
      receiptCheck: (attempt) async {
        steps.add('consulta:${attempt.key}');
        return const CommercialReceiptCheck(CommercialReceiptStatus.absent);
      },
      submit: (attempt) async {
        steps.add('escritura:${attempt.key}');
        return _receipt();
      },
    );
    addTearDown(model.dispose);
    await model.load();
    expect(steps, isEmpty);
    await model.recover();
    expect(steps, ['consulta:$_key', 'escritura:$_key']);
    expect(model.proposal?.total, '2.51');
  });

  test(
    'consulta páginas comerciales y elimina duplicados sin mezclar chats',
    () async {
      final calls = <Map<String, dynamic>>[];
      final service = DirectPurchaseService.withRpc((name, args) async {
        calls.add(args);
        if (name == 'agro_listar_negociaciones_chat') {
          return {
            'negociaciones': [
              {'id_negociacion': _negotiation},
            ],
            'cursor': args.containsKey('p_antes_id')
                ? null
                : {'id': _negotiation, 'fecha': '2026-12-04T12:00:00+00:00'},
          };
        }
        return {
          'id_negociacion': _negotiation,
          'id_chat': _chat,
          'id_producto': _product,
          'origen': 'precio_publicado',
          'estado': 'pendiente',
          'propuestas': [],
        };
      });
      final deals = await service.readChat(_chat, () => true);
      expect(deals.single.id, _negotiation);
      expect(calls[1]['p_antes_id'], _negotiation);
      expect(calls, hasLength(3));
    },
  );

  testWidgets(
    'tarjeta estrecha conserva el origen, la versión y acciones autorizadas',
    (tester) async {
      final deal = CommercialNegotiation.fromMap({
        'id_negociacion': _negotiation,
        'id_chat': _chat,
        'id_producto': _product,
        'origen': 'precio_publicado',
        'estado': 'pendiente',
        'id_propuesta_actual': _proposal,
        'puede_evaluar_aceptacion': true,
        'propuestas': [
          for (final current in [false, true])
            {
              'id_propuesta': current ? _proposal : 'anterior',
              'version': current ? 2 : 1,
              'unidad': 'kg',
              'cantidad': '1.25',
              'precio_unitario': '2.1234',
              'total': '2.65',
              'moneda': 'USD',
              'id_autor': _seller,
              'observacion': 'Revisar en la feria',
              'estado': current ? 'pendiente' : 'sustituida',
            },
        ],
      });
      expect(
        commercialActions(deal, deal.proposals.first, _buyer, canOffer: true),
        isEmpty,
      );
      expect(
        commercialActions(deal, deal.proposals.last, _seller, canOffer: true),
        ['cancelar'],
      );
      expect(
        commercialActions(deal, deal.proposals.last, _buyer, canOffer: false),
        ['aceptar', 'rechazar'],
      );
      final actions = <String>[];
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                for (final version in deal.proposals)
                  CommercialProposalCard(
                    product: 'Tomate',
                    deal: deal,
                    proposal: version,
                    author: 'Productor',
                    actions: commercialActions(
                      deal,
                      version,
                      _buyer,
                      canOffer: true,
                    ),
                    onAction: actions.add,
                  ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Solicitud al precio publicado'), findsNWidgets(2));
      expect(find.text('Sustituida por contraoferta'), findsOneWidget);
      expect(find.text('Precio unitario: USD 2,1234'), findsNWidgets(2));
      expect(find.text('Contraofertar'), findsOneWidget);
      await tester.ensureVisible(find.text('Contraofertar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Contraofertar'));
      expect(actions, ['contraofertar']);
      expect(tester.takeException(), isNull);
    },
  );

  test('una respuesta persiste producto, chat, versión y condiciones antes de enviar', () async {
    final slot = _Slot();
    final deal = CommercialNegotiation.fromMap({
      'id_negociacion': _negotiation,
      'id_chat': _chat,
      'id_producto': _product,
      'origen': 'precio_publicado',
      'estado': 'pendiente',
      'id_propuesta_actual': _proposal,
      'puede_evaluar_aceptacion': true,
      'propuestas': [
        {
          'id_propuesta': _proposal,
          'version': 1,
          'unidad': 'kg',
          'fase': 'venta directa',
          'cantidad': '1.25',
          'precio_unitario': '2.01',
          'total': '2.51',
          'moneda': 'USD',
          'estado': 'pendiente',
          'id_autor': _seller,
        },
      ],
    });
    final sent = <Map<String, dynamic>>[];
    final model = _model(
      slot: slot,
      submit: (attempt) async {
        expect(slot.current?.commercialArguments, attempt.commercialArguments);
        sent.add(attempt.commercialArguments);
        if (sent.length == 1) throw TimeoutException('Sin respuesta');
        return CommercialReceipt.fromMap({
          ..._receiptMap,
          'estado': 'aceptada',
        });
      },
    );
    addTearDown(model.dispose);
    await model.load();
    await model.submitAction(
      action: 'aceptar',
      chatId: _chat,
      productName: 'Tomate',
      deal: deal,
      version: deal.proposals.single,
    );
    expect(model.pending?.key, _key);
    await model.recover();
    expect(sent, hasLength(2));
    expect(sent.last, sent.first);
    expect(sent.last['p_version'], 1);
    expect(sent.last['p_unidad_esperada'], 'kg');
    expect(sent.last['p_fase_esperada'], 'venta directa');
    expect(model.receipt?.status, 'aceptada');
    expect(slot.current, isNull);
  });

  test(
    'una unidad cambiada antes de enviar exige volver a confirmar',
    () async {
      var unit = ProductUnit.kg;
      final model = _model(
        slot: _Slot(),
        lot: () async => _lot(unit: unit),
        submit: (_) async => fail('La unidad revisada ya no está vigente'),
      );
      addTearDown(model.dispose);
      await model.load();
      unit = ProductUnit.lb;
      await model.submit(model.product!, '1.25', '');
      expect(model.error, contains('Cambió la unidad'));
      expect(model.product?.unit, ProductUnit.lb);
      expect(model.pending, isNull);
    },
  );

  test(
    'un reintento con precio obsoleto y sin recibo permite reconfirmar',
    () async {
      var price = 2.01;
      var sends = 0;
      final model = _model(
        slot: _Slot(),
        lot: () async => _lot(price: price),
        submit: (_) async {
          if (sends++ == 0) throw TimeoutException('Sin respuesta');
          throw const PurchaseFailure(
            'Cambió el precio.',
            definitive: true,
            refresh: true,
            noReceipt: true,
          );
        },
      );
      addTearDown(model.dispose);
      await model.load();
      await model.submit(model.product!, '1', '');
      expect(model.pending?.key, _key);
      price = 3.50;
      await model.recover();
      expect(model.pending, isNull);
      expect(model.product?.unitPrice, 3.5);
      expect(model.canSubmit, true);
      expect(sends, 2);
    },
  );

  test('autoriza fases, excluye propio, agotado, oculto y orgánico', () {
    expect(canRequestDirectPurchase(_lot(), _buyer), true);
    expect(canRequestDirectPurchase(_lot(phase: 'Preventa'), _buyer), true);
    for (final lot in [
      _lot(seller: _buyer),
      _lot(stock: 0),
      _lot(published: false),
      _lot(phase: 'Aprovechamiento orgánico'),
      _lot(phase: 'Canales alternativos'),
      _lot(price: 0),
      _lot(price: 2.12345),
    ]) {
      expect(canRequestDirectPurchase(lot, _buyer), false);
    }
  });

  test('valida cantidad, unidad y redondeo decimal exacto', () {
    final model = _model(slot: _Slot());
    addTearDown(model.dispose);
    expect(model.validateQuantity('1,25', _lot()), isNull);
    expect(
      model.validateQuantity('1,25', _lot(unit: ProductUnit.unidad)),
      isNotNull,
    );
    expect(model.validateQuantity('5,01', _lot()), contains('disponibilidad'));
    expect(model.validateQuantity('1,251', _lot()), isNotNull);
    expect(estimatePurchaseCents('1.25', '2.1234'), BigInt.from(265));
    expect(estimatePurchaseCents('1.25', '2.012'), BigInt.from(252));
  });

  test(
    'clasifica conflicto de precio y conserva datos congelados en el detalle',
    () async {
      final service = DirectPurchaseService.withRpc((rpc, args) async {
        if (rpc == 'agro_operar_negociacion_v2') {
          expect(args, {
            'p_accion': 'crear_directa',
            'p_producto': _product,
            'p_chat': _chat,
            'p_cantidad': '1.25',
            'p_precio': '2.0100',
            'p_unidad_esperada': 'kg',
            'p_fase_esperada': 'venta directa',
            'p_clave': _key,
          });
          throw const PostgrestException(
            code: 'P0001',
            message: 'Privado',
            details: 'precio_publicado_cambio',
          );
        }
        expect(rpc, 'agro_consultar_negociacion');
        expect(args, {'p_negociacion': _negotiation});
        return {
          'id_negociacion': _negotiation,
          'id_chat': _chat,
          'id_producto': _product,
          'origen': 'precio_publicado',
          'estado': 'pendiente',
          'propuestas': [
            {
              'id_propuesta': _proposal,
              'version': 1,
              'unidad': 'kg',
              'cantidad': '1.25',
              'precio_unitario': '2.1234',
              'total': '2.65',
              'moneda': 'USD',
              'estado': 'pendiente',
            },
          ],
        };
      });
      final attempt = DirectPurchaseAttempt(
        account: _buyer,
        productId: _product,
        productName: 'Tomate',
        chatId: _chat,
        key: _key,
        quantity: '1.25',
        unit: ProductUnit.kg,
        reviewedPhase: 'venta directa',
        expectedPrice: '2.0100',
        observation: '',
      );
      await expectLater(
        service.submit(attempt),
        throwsA(
          isA<PurchaseFailure>().having(
            (error) => error.refresh,
            'reconfirmación',
            true,
          ),
        ),
      );
      expect(
        (await service.read(_negotiation)).proposals.single.price,
        '2.1234',
      );
    },
  );

  test(
    'conflicto de precio exige otra confirmación y no cambia stock',
    () async {
      final slot = _Slot();
      var price = 2.01;
      final sends = <String>[];
      final model = _model(
        slot: slot,
        lot: () async => _lot(price: price),
        submit: (attempt) async {
          expect(slot.current?.toMap(), attempt.toMap());
          sends.add(attempt.expectedPrice);
          if (sends.length == 1) {
            price = 3.50;
            throw const PurchaseFailure(
              'Cambió el precio.',
              definitive: true,
              refresh: true,
            );
          }
          return _receipt();
        },
        detail: (_) async => _detail(price: '3.5', total: '4.38'),
      );
      addTearDown(model.dispose);
      await model.load();
      await model.submit(model.product!, '1,25', '');
      expect(sends, ['2.0100']);
      expect(model.pending, isNull);
      expect(model.product?.unitPrice, 3.50);
      expect(model.receipt, isNull);
      await model.submit(model.product!, '1,25', '');
      expect(sends, ['2.0100', '3.5000']);
      expect(model.proposal?.price, '3.5');
      expect(model.product?.availableQuantity, 5);
    },
  );

  test(
    'reabre el diario real sin escribir y recupera argumentos originales',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'agro-compra-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      NativeDirectPurchaseSlot slot([
        String account = _buyer,
        String product = _product,
      ]) => NativeDirectPurchaseSlot(account, product, () async => directory);
      final sends = <Map<String, dynamic>>[];
      final first = _model(
        slot: slot(),
        submit: (attempt) async {
          expect((await slot().read())?.chatId, _chat);
          sends.add(attempt.arguments);
          throw TimeoutException('Sin conexión');
        },
      );
      await first.load();
      await first.submit(first.product!, '1,25', ' Mi solicitud ');
      expect(first.receipt, isNull);
      first.dispose();
      expect(await slot(_seller).read(), isNull);
      expect(await slot(_buyer, _chat).read(), isNull);
      final second = _model(
        slot: slot(),
        lot: () async => fail('Recuperar no depende del precio del catálogo'),
        submit: (attempt) async {
          sends.add(attempt.arguments);
          return _receipt();
        },
      );
      addTearDown(second.dispose);
      await second.load();
      expect(sends, hasLength(1));
      await second.recover();
      expect(sends, hasLength(2));
      expect(sends.last, sends.first);
      expect(sends.last['p_clave'], _key);
      expect(second.proposal?.price, '2.01');
      expect(await slot().read(), isNull);
    },
  );

  test(
    'conserva una confirmación cuando falla la consulta posterior',
    () async {
      var sends = 0;
      var reads = 0;
      final slot = _Slot();
      final model = _model(
        slot: slot,
        submit: (_) async {
          sends++;
          return _receipt();
        },
        detail: (_) async {
          if (reads++ == 0) throw StateError('Fallo de red');
          return _detail();
        },
      );
      addTearDown(model.dispose);
      await model.load();
      await model.submit(model.product!, '1,25', '');
      expect(model.receipt, isNotNull);
      expect(model.proposal, isNull);
      expect(model.error, contains('Solicitud confirmada'));
      expect(slot.current?.key, _key);
      await model.recover();
      expect(sends, 1);
      expect(model.proposal?.total, '2.51');
      expect(slot.current, isNull);
    },
  );

  test('no escribe sin persistencia, bandera o contacto autorizado', () async {
    for (final (enabled, contact, fails) in [
      (false, true, false),
      (true, false, false),
      (true, true, true),
    ]) {
      final slot = _Slot()..failSave = fails;
      final model = _model(
        slot: slot,
        enabled: enabled,
        contact: () async =>
            PurchaseContact(chatId: contact ? _chat : null, pending: !contact),
        submit: (_) async => fail('No debe enviar'),
      );
      await model.load();
      if (enabled) await model.submit(model.product!, '1', '');
      expect(slot.current, isNull);
      if (fails) expect(model.error, contains('No se envió'));
      model.dispose();
    }
  });

  test(
    'descarta respuestas atrasadas y conserva diario al cambiar de cuenta',
    () async {
      var active = true;
      final response = Completer<CommercialReceipt>();
      final started = Completer<void>();
      final slot = _Slot();
      final model = _model(
        slot: slot,
        active: () => active,
        submit: (_) {
          started.complete();
          return response.future;
        },
        detail: (_) async => fail('No debe consultar con otra cuenta'),
      );
      addTearDown(model.dispose);
      await model.load();
      final sending = model.submit(model.product!, '1', '');
      await started.future;
      active = false;
      model.invalidateSession();
      response.complete(_receipt());
      await sending;
      expect(model.active, false);
      expect(model.receipt, isNull);
      expect(slot.current?.key, _key);
    },
  );

  testWidgets(
    'contacto pendiente, formulario estrecho y comprobante autorizado',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final auth = _Auth();
      addTearDown(auth.dispose);
      var contact = const PurchaseContact(pending: true);
      var writes = 0;
      final model = _model(
        slot: _Slot(),
        contact: () async => contact,
        submit: (_) async {
          writes++;
          return _receipt();
        },
      );
      await tester.pumpWidget(_app(DirectPurchaseView(model: model), auth));
      await tester.pumpAndSettle();
      expect(find.textContaining('Contacto pendiente'), findsOneWidget);
      expect(find.text('Confirmar solicitud'), findsNothing);
      contact = const PurchaseContact(chatId: _chat);
      await tester.tap(find.text('Actualizar condiciones y contacto'));
      await tester.pumpAndSettle();
      expect(find.text('Productor: María'), findsOneWidget);
      final input = find.widgetWithText(
        TextFormField,
        'Cantidad solicitada (kg)',
      );
      await tester.ensureVisible(input);
      await tester.enterText(input, '1,25');
      await tester.pumpAndSettle();
      expect(find.text('Importe estimado: USD 2,51'), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final confirm = find.text('Confirmar solicitud');
      await tester.scrollUntilVisible(
        confirm,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(confirm);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(writes, 1);
      expect(find.text('Solicitud confirmada'), findsOneWidget);
      expect(find.text('Precio congelado: USD 2,01'), findsOneWidget);
      expect(find.text('Importe: USD 2,51'), findsOneWidget);
      auth.switchAccount(_seller);
      await tester.pumpAndSettle();
      expect(find.text('Solicitud comercial no disponible.'), findsOneWidget);
      expect(find.text('Importe: USD 2,51'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('la bandera apagada y el propietario no muestran compra', (
    tester,
  ) async {
    final auth = _Auth();
    addTearDown(auth.dispose);
    expect(commercialNegotiationEnabled, false);
    for (final (enabled, lot) in [
      if (!comp01Enabled) (false, _lot()),
      (true, _lot(seller: _buyer)),
    ]) {
      await tester.pumpWidget(
        _app(
          DirectPurchaseEntry(
            productId: _product,
            product: lot,
            enabled: enabled,
          ),
          auth,
        ),
      );
      expect(find.text('Solicitar compra'), findsNothing);
      expect(find.text('Recuperar solicitud de compra'), findsNothing);
    }
  });
}
