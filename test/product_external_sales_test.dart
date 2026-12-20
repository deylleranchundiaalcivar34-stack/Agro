import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/models/product_inventory.dart';
import 'package:proyecto_agro/features/products/data/models/product_inventory_history.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/services/inventory_pending_native.dart';
import 'package:proyecto_agro/features/products/data/services/inventory_pending_slot.dart';
import 'package:proyecto_agro/features/products/data/services/product_inventory_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/product_inventory_history_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/product_inventory_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_inventory_history_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_inventory_view.dart';

import 'inventory_test_support.dart';

const _key = '91111111-1111-4111-8111-111111111111';
const _sale = ExternalInventoryFields(
  unit: ProductUnit.kg,
  channel: 'feria',
  effectiveDate: '2026-11-01',
  unitPrice: '2.1234',
);
const _correction = ExternalInventoryFields(
  unit: ProductUnit.kg,
  originalId: '9007199254740993',
  recovered: true,
);

ProductInventory _stock([
  double quantity = 5,
  ProductUnit unit = ProductUnit.kg,
]) => ProductInventory(
  productId: 'lot',
  quantity: quantity,
  unit: unit,
  incorporated: true,
);

// Reproduce las ventas y correcciones del contrato V2 sin usar Supabase.
Map<String, dynamic> _row(
  String id, {
  bool correction = false,
  double qty = 1.25,
}) => {
  'id_movimiento': id,
  'tipo': correction ? 'correccion_venta_externa' : 'venta_externa',
  'unidad_medida': 'kg',
  'cantidad': qty,
  'saldo_anterior': 5,
  'saldo_posterior': 3.75,
  'registrado_en': '2026-12-02T12:15:00Z',
  'motivo': 'Feria',
  'id_original': correction ? _correction.originalId : null,
};

ProductInventoryViewModel _model({
  required InventoryPendingSlot journal,
  required Future<void> Function(String, InventoryMovement) move,
  Future<InventoryReceipt> Function(String, InventoryMovement)? receipt,
  Future<ProductInventory> Function(String)? stock,
  Future<void> Function()? history,
  Future<int> Function(String, bool Function())? corrected,
  bool Function()? active,
  bool enabled = true,
  String phase = 'Venta directa',
}) => ProductInventoryViewModel(
  productId: 'lot',
  journal: journal,
  sessionActive: active ?? () => true,
  read: stock ?? (_) async => _stock(),
  readCorrectedHundredths: corrected,
  checkHistoryV2: history ?? () async {},
  externalEnabled: enabled,
  phaseName: phase,
  move: move,
  receipt: receipt ?? (_, _) async => InventoryReceipt.absent,
  newKey: () => _key,
);

class _Auth extends ChangeNotifier implements AuthViewModel {
  @override
  UserRole get selectedRole => UserRole.producer;
  @override
  bool get isAdminProducerMode => false;
  @override
  User get currentUser => const User(
    id: 'owner',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '',
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(Widget child, _Auth auth) =>
    ChangeNotifierProvider<AuthViewModel>.value(
      value: auth,
      child: MaterialApp(home: child),
    );

void main() {
  test('valida centavos, cantidades individuales y distingue cero de nulo', () {
    expect(ExternalInventoryFields.estimateCents(1.25, '2.1234'), 265);
    expect(ExternalInventoryFields.estimateCents(1.25, '0'), 0);
    expect(ExternalInventoryFields.validatePrice('1,12345'), isNotNull);
    expect(ExternalInventoryFields.validatePrice('99999999.9999'), isNotNull);
    const individual = ExternalInventoryFields(
      unit: ProductUnit.unidad,
      channel: 'otro',
    );
    expect(individual.validFor(InventoryAction.externalSale, 1, ''), isTrue);
    expect(
      individual.validFor(InventoryAction.externalSale, 1.25, ''),
      isFalse,
    );
    expect(individual.unitPrice, isNull);
  });

  test('escribe las dos RPC y verifica los argumentos canónicos', () async {
    final service = ProductInventoryService.withRpc((name, args) async {
      if (name == 'agro_registrar_venta_externa') {
        expect(args, {
          'p_producto': 'lot',
          'p_cantidad': 1.25,
          'p_unidad': 'kg',
          'p_canal': 'feria',
          'p_clave': _key,
          'p_fecha_efectiva': '2026-11-01',
          'p_precio_unitario': '2.1234',
          'p_observacion': 'Prueba',
        });
        return _row('2');
      }
      if (name == 'agro_corregir_venta_externa') {
        expect(args['p_original'], _correction.originalId);
        expect(args['p_stock_recuperado'], true);
        return _row('3', correction: true);
      }
      expect(name, 'agro_verificar_venta_externa');
      expect(args['p_solicitud'], {
        'tipo': 'correccion_venta_externa',
        'cantidad': 1.25,
        'unidad': null,
        'fecha_efectiva': null,
        'precio_unitario': null,
        'importe_declarado': null,
        'canal': null,
        'observacion': null,
        'id_original': _correction.originalId,
        'motivo': 'Devolución',
        'recuperado': true,
      });
      return {'estado': 'confirmado'};
    });
    await service.move(
      'lot',
      const InventoryMovement(
        action: InventoryAction.externalSale,
        quantity: 1.25,
        reason: 'Prueba',
        key: _key,
        external: _sale,
      ),
    );
    const correction = InventoryMovement(
      action: InventoryAction.externalCorrection,
      quantity: 1.25,
      reason: 'Devolución',
      key: _key,
      external: _correction,
    );
    await service.move('lot', correction);
    expect(await service.verify('lot', correction), InventoryReceipt.confirmed);
  });

  test('acumula todas las páginas autorizadas de correcciones', () async {
    final cursors = <Object?>[];
    final service = ProductInventoryService.withRpc((name, args) async {
      expect(name, 'agro_listar_movimientos_inventario_v2');
      expect(args['p_tipos'], ['correccion_venta_externa']);
      cursors.add(args['p_antes_de']);
      return cursors.length == 1
          ? {
              'movimientos': [_row('8', correction: true)],
              'cursor': '8',
            }
          : {
              'movimientos': [_row('7', correction: true, qty: 0.75)],
              'cursor': null,
            };
    });
    expect(
      await service.correctedHundredths(
        'lot',
        _correction.originalId!,
        () => true,
      ),
      200,
    );
    expect(cursors, [null, '8']);
    await expectLater(
      service.correctedHundredths('lot', _correction.originalId!, () => false),
      throwsStateError,
    );
    expect(cursors, [null, '8']);
  });

  test(
    'persiste antes del envío, reabre sin escribir y reintenta con igual UUID',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'agro-venta-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      NativeInventoryPendingSlot slot(
        String account, [
        String product = 'lot',
      ]) => NativeInventoryPendingSlot(
        account: account,
        product: product,
        directory: () async => directory,
      );
      final sent = <InventoryMovement>[];
      final first = _model(
        journal: slot('a'),
        move: (_, movement) async {
          final saved = await slot('a').read();
          expect(saved?.movement.external?.toMap(), _sale.toMap());
          sent.add(movement);
          throw TimeoutException('Sin conexión');
        },
      );
      await first.load();
      expect(
        await first.submit(
          InventoryAction.externalSale,
          1.25,
          ' Feria ',
          external: _sale,
        ),
        false,
      );
      expect(first.recoveryMessage, contains('Verifica'));
      first.dispose();
      expect(await slot('b').read(), isNull);
      expect(await slot('a', 'otro').read(), isNull);
      final second = _model(
        journal: slot('a'),
        move: (_, movement) async => sent.add(movement),
      );
      addTearDown(second.dispose);
      await second.load();
      expect(sent, hasLength(1));
      expect(await second.retry(), true);
      expect(sent.map((movement) => movement.key), [_key, _key]);
      expect(sent.last.external?.toMap(), sent.first.external?.toMap());
      expect(sent.last.reason, 'Feria');
      expect(await slot('a').read(), isNull);
    },
  );

  test(
    'falla al persistir sin llamar RPC y no vende por encima del stock',
    () async {
      final journal = MemoryInventoryJournal()..failSave = true;
      final model = _model(
        journal: journal,
        move: (_, _) async => fail('No debe enviar'),
      );
      addTearDown(model.dispose);
      await model.load();
      expect(
        await model.submit(
          InventoryAction.externalSale,
          6,
          '',
          external: _sale,
        ),
        false,
      );
      expect(model.error, contains('saldo libre'));
      expect(
        await model.submit(
          InventoryAction.externalSale,
          2,
          '',
          external: _sale,
        ),
        false,
      );
      expect(model.storageError, contains('No se envió'));
    },
  );

  test('recibo confirmado y fallo de saldo son independientes', () async {
    final journal = MemoryInventoryJournal();
    journal.current = PendingInventoryOperation(
      const InventoryMovement(
        action: InventoryAction.externalCorrection,
        quantity: 1.25,
        reason: 'Devuelto',
        key: _key,
        external: _correction,
      ),
      DateTime.utc(2026, 12, 1),
    );
    var reads = 0;
    final model = _model(
      journal: journal,
      move: (_, _) async => fail('No debe reenviar un recibo confirmado'),
      receipt: (_, _) async => InventoryReceipt.confirmed,
      stock: (_) async {
        if (reads++ > 0) throw StateError('Sin saldo');
        return _stock();
      },
    );
    addTearDown(model.dispose);
    await model.load();
    expect(await model.retry(), true);
    expect(model.confirmedAction, InventoryAction.externalCorrection);
    expect(model.pending, isNull);
    expect(model.error, contains('No se pudo consultar'));
  });

  test('banderas y fases bloquean el sondeo o la escritura externa', () async {
    // Sin definición explícita se mantiene el valor seguro del APK anterior.
    if (!const bool.hasEnvironment('AGRO_EXTERNAL_SALES_ENABLED')) {
      expect(externalSalesEnabled, isFalse);
    }
    // El candidato debe poder utilizar V2 en una fase comercial habilitada.
    final candidate = _model(
      journal: MemoryInventoryJournal(),
      enabled: inventoryEnabled && externalSalesEnabled,
      move: (_, _) async => fail('Consultar la disponibilidad no escribe'),
    );
    addTearDown(candidate.dispose);
    await candidate.load();
    expect(candidate.canSellExternally, inventoryEnabled && externalSalesEnabled);
    for (final (enabled, phase) in [
      (false, 'Venta directa'),
      (true, 'Preventa'),
      (true, 'Aprovechamiento orgánico'),
    ]) {
      final model = _model(
        journal: MemoryInventoryJournal(),
        enabled: enabled,
        phase: phase,
        history: () async => fail('V2 no se debe consultar'),
        move: (_, _) async => fail('No debe enviar'),
      );
      await model.load();
      expect(model.canSellExternally, false);
      expect(
        await model.submit(
          InventoryAction.externalSale,
          1,
          '',
          external: _sale,
        ),
        false,
      );
      model.dispose();
    }
  });

  test(
    'si cambia la sesión durante el sondeo V2 se descarta su respuesta',
    () async {
      var active = true;
      final pending = Completer<void>();
      final model = _model(
        journal: MemoryInventoryJournal(),
        active: () => active,
        history: () => pending.future,
        move: (_, _) async => fail('No debe enviar'),
      );
      addTearDown(model.dispose);
      final loading = model.load();
      await Future<void>.delayed(Duration.zero);
      active = false;
      pending.complete();
      await loading;
      expect(model.canSellExternally, false);
    },
  );

  testWidgets('envía el formulario de venta y relee saldo e historial', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final auth = _Auth();
    final journal = MemoryInventoryJournal();
    var quantity = 5.0;
    var historyReads = 0;
    final model = _model(
      journal: journal,
      stock: (_) async => _stock(quantity),
      move: (_, movement) async {
        expect(journal.current?.movement.key, _key);
        expect(movement.external?.unitPrice, '2.1234');
        quantity = 3.75;
      },
    );
    addTearDown(model.dispose);
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      _app(
        ProductInventoryView(
          productName: 'Tomate',
          ownerId: 'owner',
          enabled: true,
          model: model,
          historyBuilder: (_) => ProductInventoryHistoryView(
            productName: 'Tomate',
            ownerId: 'owner',
            enabled: true,
            phaseName: 'Venta directa',
            createModel: () => ProductInventoryHistoryViewModel(
              readStock: () async => _stock(quantity),
              readHistory: (_, _, _, _) async {
                historyReads++;
                return InventoryHistoryPage([
                  InventoryHistoryItem.fromMap(_row('2')),
                ], null);
              },
            ),
          ),
        ),
        auth,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registrar venta fuera de Agro+'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Cantidad vendida (kg)'),
      '1,25',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Precio unitario (USD, opcional)'),
      '2,1234',
    );
    await tester.pumpAndSettle();
    expect(find.text('Saldo disponible: 5 kg → 3,75 kg'), findsOneWidget);
    final channel = find.text('Canal de venta');
    await tester.ensureVisible(channel);
    await tester.tap(channel);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Feria').last);
    await tester.pumpAndSettle();
    expect(find.text('Importe estimado: USD 2,65'), findsOneWidget);
    // Simula que el teclado reduce el área útil durante la confirmación.
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar venta'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(historyReads, 1);
    expect(find.text('Saldo actual: 3,75 kg'), findsOneWidget);
    expect(find.text('Venta externa · −1,25 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('corrige desde V2 y exige límite, motivo y recuperación física', (
    tester,
  ) async {
    final auth = _Auth();
    var corrected = 50;
    var writes = 0;
    var historyReads = 0;
    final inventory = _model(
      journal: MemoryInventoryJournal(),
      corrected: (id, _) async {
        expect(id, _correction.originalId);
        return corrected;
      },
      move: (_, movement) async {
        expect(movement.external?.recovered, true);
        expect(movement.quantity, 0.75);
        corrected += 75;
        writes++;
      },
    );
    addTearDown(auth.dispose);
    addTearDown(inventory.dispose);
    await inventory.load();
    await tester.pumpWidget(
      _app(
        ProductInventoryHistoryView(
          productName: 'Tomate',
          phaseName: 'Venta directa',
          ownerId: 'owner',
          enabled: true,
          inventory: inventory,
          createModel: () => ProductInventoryHistoryViewModel(
            readStock: () async => _stock(),
            readHistory: (_, _, _, _) async {
              historyReads++;
              return InventoryHistoryPage([
                if (writes > 0)
                  InventoryHistoryItem.fromMap(
                    _row('9007199254740994', correction: true, qty: 0.75),
                  ),
                InventoryHistoryItem.fromMap(_row(_correction.originalId!)),
              ], null);
            },
          ),
        ),
        auth,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Venta externa · −1,25 kg'));
    await tester.pumpAndSettle();
    final correct = find.text('Corregir venta');
    await tester.ensureVisible(correct);
    await tester.tap(correct);
    await tester.pumpAndSettle();
    expect(find.text('Ya restituido: 0,5 kg'), findsOneWidget);
    expect(find.text('Máximo por restituir: 0,75 kg'), findsOneWidget);
    final input = find.widgetWithText(
      TextFormField,
      'Cantidad recuperada (kg)',
    );
    await tester.enterText(input, '1');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Motivo'),
      'Devuelto',
    );
    await tester.tap(find.text('Confirmar corrección'));
    await tester.pumpAndSettle();
    expect(
      find.text('La cantidad supera lo pendiente de restituir.'),
      findsOneWidget,
    );
    expect(writes, 0);
    await tester.enterText(input, '0,75');
    await tester.pump();
    expect(find.text('Saldo disponible: 5 kg → 5,75 kg'), findsOneWidget);
    await tester.tap(find.text('Confirmar corrección'));
    await tester.pumpAndSettle();
    expect(find.text('Confirma la recuperación física.'), findsOneWidget);
    final check = find.byType(CheckboxListTile);
    await tester.ensureVisible(check);
    await tester.tap(check);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar corrección'));
    await tester.pumpAndSettle();
    expect(writes, 1);
    expect(historyReads, 2);
    expect(find.text('Corrección de venta externa · +0,75 kg'), findsOneWidget);
  });
}
