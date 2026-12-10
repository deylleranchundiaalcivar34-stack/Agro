import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/products/data/models/product_inventory.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/services/inventory_pending_native.dart';
import 'package:proyecto_agro/features/products/data/services/product_inventory_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/product_inventory_viewmodel.dart';

import 'inventory_test_support.dart';

const _key = '11111111-1111-4111-8111-111111111111';
const _stock = ProductInventory(
  productId: 'lote',
  quantity: 5,
  unit: ProductUnit.kg,
  incorporated: true,
);

void main() {
  test('reabre el diario sin enviar y reintenta el delta original con el mismo UUID', () async {
    final directory = await Directory.systemTemp.createTemp(
      'agro-inventario-test',
    );
    addTearDown(() => directory.delete(recursive: true));
    NativeInventoryPendingSlot slot([
      String account = 'a',
      String product = 'lote',
    ]) => NativeInventoryPendingSlot(
      account: account,
      product: product,
      directory: () async => directory,
    );
    final requests = <InventoryMovement>[];
    final firstSlot = slot();
    final first = ProductInventoryViewModel(
      productId: 'lote',
      journal: firstSlot,
      sessionActive: () => true,
      read: (_) async => _stock,
      receipt: (_, _) async => throw StateError('No debe verificar'),
      newKey: () => _key,
      move: (_, movement) async {
        expect((await firstSlot.read())?.movement.key, _key);
        requests.add(movement);
        throw TimeoutException('Sin respuesta');
      },
    );
    await first.load();
    expect(
      await first.submit(InventoryAction.adjustment, -1.25, ' Corrección '),
      isFalse,
    );
    final originalDate = first.pendingOperation?.createdAt.toUtc();
    first.dispose();

    expect(await slot('otra').read(), isNull);
    expect(await slot('a', 'otro-producto').read(), isNull);
    final reopened = ProductInventoryViewModel(
      productId: 'lote',
      journal: slot(),
      sessionActive: () => true,
      read: (_) async => _stock,
      newKey: () => throw StateError('Conservar UUID'),
      receipt: (_, _) async => InventoryReceipt.absent,
      move: (_, movement) async {
        requests.add(movement);
      },
    );
    addTearDown(reopened.dispose);
    await reopened.load();
    expect(requests, hasLength(1));
    expect(reopened.pendingOperation?.createdAt.toUtc(), originalDate);
    expect(reopened.canMove, isFalse);
    expect(await reopened.verify(), isFalse);
    expect(requests, hasLength(1));
    expect(await reopened.retry(), isTrue);
    expect(requests, hasLength(2));
    expect(requests.last.key, _key);
    expect(requests.last.quantity, -1.25);
    expect(requests.last.reason, 'Corrección');
    expect(requests.last.action, InventoryAction.adjustment);
    expect(await slot().read(), isNull);
  });

  test('si el servidor confirmó, reintentar solo consulta el recibo, aun con fallo de saldo', () async {
    final journal = MemoryInventoryJournal();
    var writes = 0;
    ProductInventoryViewModel open({required bool first}) =>
        ProductInventoryViewModel(
          productId: 'lote',
          journal: journal,
          sessionActive: () => true,
          read: (_) async {
            if (!first) throw StateError('Fallo de consulta posterior');
            return _stock;
          },
          receipt: (_, _) async => InventoryReceipt.confirmed,
          move: (_, _) async {
            writes++;
            throw TimeoutException('Confirmado sin respuesta');
          },
        );
    final first = open(first: true);
    await first.load();
    expect(await first.submit(InventoryAction.entry, 1.25, 'Cosecha'), isFalse);
    first.dispose();

    final reopened = open(first: false);
    addTearDown(reopened.dispose);
    await reopened.load();
    expect(writes, 1);
    expect(await reopened.retry(), isTrue);
    expect(writes, 1);
    expect(journal.current, isNull);
    expect(reopened.changed, isTrue);
    expect(reopened.error, contains('consultar el inventario'));
  });

  test(
    'un error de persistencia impide enviar y permite volver a consultar',
    () async {
      final journal = MemoryInventoryJournal()..failSave = true;
      var writes = 0;
      final model = ProductInventoryViewModel(
        productId: 'lote',
        journal: journal,
        sessionActive: () => true,
        read: (_) async => _stock,
        receipt: (_, _) async => InventoryReceipt.absent,
        move: (_, _) async {
          writes++;
        },
      );
      addTearDown(model.dispose);
      await model.load();
      expect(await model.submit(InventoryAction.loss, 1, 'Pérdida'), isFalse);
      expect(writes, 0);
      expect(model.storageError, contains('No se envió'));
      journal.failSave = false;
      expect(await model.submit(InventoryAction.loss, 1, 'Pérdida'), isTrue);
      expect(writes, 1);
    },
  );

  test('cambio de cuenta o cierre de sesión durante la verificación cancela el envío', () async {
    String? account = 'cuenta';
    final journal = MemoryInventoryJournal();
    final lookup = Completer<InventoryReceipt>();
    final model = ProductInventoryViewModel(
      productId: 'lote',
      journal: journal,
      sessionActive: () => account == 'cuenta',
      read: (_) async => _stock,
      receipt: (_, _) => lookup.future,
      move: (_, _) async => throw TimeoutException('Incierto'),
    );
    addTearDown(model.dispose);
    await model.load();
    await model.submit(InventoryAction.loss, 1, 'Pérdida');
    final recovered = model.retry();
    account = null;
    lookup.complete(InventoryReceipt.absent);
    expect(await recovered, isFalse);
    account = 'otra';
    expect(model.canRecover, isFalse);
    expect(await model.retry(), isFalse);
    expect(journal.current, isNotNull);
    expect(model.recoveryMessage, isNull);
  });

  test(
    'el éxito con fallo de saldo o limpieza no repite la mutación',
    () async {
      final journal = MemoryInventoryJournal()..failRemove = true;
      var reads = 0;
      var writes = 0;
      final model = ProductInventoryViewModel(
        productId: 'lote',
        journal: journal,
        sessionActive: () => true,
        read: (_) async {
          if (reads++ > 0) throw StateError('No se pudo leer');
          return _stock;
        },
        receipt: (_, _) async =>
            throw StateError('El recibo ya está confirmado'),
        move: (_, _) async {
          writes++;
        },
      );
      addTearDown(model.dispose);
      await model.load();
      expect(await model.submit(InventoryAction.entry, 1, 'Cosecha'), isTrue);
      expect(model.changed, isTrue);
      expect(model.error, contains('consultar el inventario'));
      expect(model.storageError, contains('está confirmado'));
      expect(journal.current, isNotNull);
      journal.failRemove = false;
      expect(await model.retry(), isTrue);
      expect(writes, 1);
      expect(journal.current, isNull);
    },
  );

  test(
    'el servicio verifica tipo, magnitud, motivo y UUID sin usar el escritor',
    () async {
      final service = ProductInventoryService.withRpc((rpc, args) async {
        expect(rpc, 'agro_verificar_movimiento_inventario');
        expect(args, {
          'p_producto': 'lote',
          'p_clave': _key,
          'p_tipo': 'ajuste_negativo',
          'p_cantidad': 1.25,
          'p_motivo': 'Corrección',
        });
        return {'estado': 'confirmado'};
      });
      final status = await service.verify(
        'lote',
        const InventoryMovement(
          action: InventoryAction.adjustment,
          quantity: -1.25,
          reason: 'Corrección',
          key: _key,
        ),
      );
      expect(status, InventoryReceipt.confirmed);
    },
  );
}
