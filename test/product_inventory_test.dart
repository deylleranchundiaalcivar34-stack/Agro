import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/models/product_inventory.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/services/product_inventory_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/product_inventory_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_inventory_view.dart';

import 'inventory_test_support.dart';

// Auth sintético para probar que la pantalla respeta la cuenta y el modo visual.
class _Auth extends ChangeNotifier implements AuthViewModel {
  _Auth(this.selectedRole, {this.isAdminProducerMode = false});
  @override
  final UserRole selectedRole;
  @override
  final bool isAdminProducerMode;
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

ProductInventory _stock(double quantity, {bool incorporated = true}) =>
    ProductInventory(
      productId: 'lot',
      quantity: quantity,
      unit: ProductUnit.kg,
      incorporated: incorporated,
    );

void main() {
  test(
    'el destino orgánico conserva la cantidad y deshabilita movimientos',
    () async {
      final stock = ProductInventory.fromMap({
        'id_producto': 'lot',
        'cantidad_disponible': 0,
        'cantidad_organica': 6,
        'unidad_medida': 'kg',
        'incorporado': true,
      });
      final model = ProductInventoryViewModel(
        productId: 'lot',
        journal: MemoryInventoryJournal(),
        sessionActive: () => true,
        receipt: (_, _) async => InventoryReceipt.absent,
        read: (_) async => stock,
        move: (_, _) async => throw StateError('No debe escribir'),
      );
      addTearDown(model.dispose);
      await model.load();
      expect(stock.quantity, 0);
      expect(stock.organicQuantity, 6);
      expect(stock.depleted, isFalse);
      expect(model.canMove, isFalse);
      expect(await model.submit(InventoryAction.entry, 1, 'Entrada'), isFalse);
    },
  );

  test('RPC reales y parámetros por operación; saldo cero legible', () async {
    final calls = <String>[];
    final service = ProductInventoryService.withRpc((name, params) async {
      calls.add(name);
      expect(params['p_producto'], 'lot');
      if (name == 'agro_consultar_inventario') {
        return {
          'id_producto': 'lot',
          'cantidad_disponible': 0,
          'unidad_medida': 'kg',
          'incorporado': true,
        };
      }
      expect(params['p_motivo'], 'Control');
      expect(params['p_clave'], 'operacion');
      expect(params[name.contains('ajustar') ? 'p_delta' : 'p_cantidad'], 2);
      return {
        'id_producto': 'lot',
        'clave_operacion': 'operacion',
        'id_movimiento': 1,
        'saldo_posterior': 50,
      };
    });
    expect((await service.read('lot')).depleted, isTrue);
    for (final action in InventoryAction.manual) {
      await service.move(
        'lot',
        InventoryMovement(
          action: action,
          quantity: 2,
          reason: 'Control',
          key: 'operacion',
        ),
      );
    }
    expect(calls, [
      'agro_consultar_inventario',
      'agro_registrar_entrada_inventario',
      'agro_ajustar_inventario_libre',
      'agro_registrar_perdida_inventario',
    ]);
  });

  test('ausencia de RPC y errores no se interpretan como legado', () async {
    for (final code in ['PGRST202', '42501']) {
      final service = ProductInventoryService.withRpc((_, _) async {
        throw PostgrestException(code: code, message: 'Error interno');
      });
      final model = ProductInventoryViewModel(
        productId: 'lot',
        journal: MemoryInventoryJournal(),
        sessionActive: () => true,
        receipt: (_, _) async => InventoryReceipt.absent,
        read: service.read,
        move: service.move,
      );
      await model.load();
      expect(model.unavailable, code == 'PGRST202');
      expect(model.error, isNotNull);
      expect(model.stock, isNull);
      expect(model.canMove, isFalse);
      model.dispose();
    }
  });

  test(
    'incertidumbre conserva argumentos e impide envíos duplicados',
    () async {
      final first = Completer<void>();
      final requests = <InventoryMovement>[];
      int reads = 0;
      final model = ProductInventoryViewModel(
        productId: 'lot',
        journal: MemoryInventoryJournal(),
        sessionActive: () => true,
        receipt: (_, _) async => InventoryReceipt.absent,
        newKey: () => 'clave',
        read: (_) async => _stock(++reads == 1 ? 10 : 41),
        move: (_, movement) async {
          requests.add(movement);
          if (requests.length == 1) await first.future;
        },
      );
      await model.load();
      final waiting = model.submit(InventoryAction.adjustment, -2, ' Ajuste ');
      expect(await model.submit(InventoryAction.loss, 1, 'Control'), isFalse);
      first.completeError(TimeoutException('sin respuesta'));
      expect(await waiting, isFalse);
      expect(model.pending?.key, 'clave');
      expect(await model.retry(), isTrue);
      expect(identical(requests[0], requests[1]), isTrue);
      expect(requests.last.reason, 'Ajuste');
      expect(model.stock?.quantity, 41);
      expect(model.pending, isNull);
      model.dispose();
    },
  );

  test('valida magnitudes, signo, unidad y motivo', () {
    expect(
      InventoryAction.entry.validateQuantity('-1', ProductUnit.kg),
      isNotNull,
    );
    expect(
      InventoryAction.loss.validateQuantity('0', ProductUnit.kg),
      isNotNull,
    );
    expect(
      InventoryAction.adjustment.validateQuantity('-1,25', ProductUnit.lb),
      isNull,
    );
    expect(
      InventoryAction.adjustment.validateQuantity('- 1', ProductUnit.lb),
      isNotNull,
    );
    expect(
      InventoryAction.adjustment.validateQuantity('1,25', ProductUnit.unidad),
      isNotNull,
    );
    expect(InventoryMovement.validateReason(' '), isNotNull);
  });

  Future<void> open(
    WidgetTester tester,
    ProductInventoryViewModel model, {
    bool? enabled,
    UserRole role = UserRole.producer,
    bool adminMode = false,
  }) async {
    final auth = _Auth(role, isAdminProducerMode: adminMode);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthViewModel>(
        create: (_) => auth,
        child: MaterialApp(
          home: enabled == null
              ? ProductInventoryView(
                  productName: 'Tomates',
                  ownerId: 'owner',
                  model: model,
                )
              : ProductInventoryView(
                  productName: 'Tomates',
                  ownerId: 'owner',
                  model: model,
                  enabled: enabled,
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('bandera desactivada y roles sin autorización no consultan', (
    tester,
  ) async {
    int reads = 0;
    final model = ProductInventoryViewModel(
      productId: 'lot',
      journal: MemoryInventoryJournal(),
      sessionActive: () => true,
      receipt: (_, _) async => InventoryReceipt.absent,
      read: (_) async {
        reads++;
        return _stock(1);
      },
      move: (_, _) async {},
    );
    expect(inventoryEnabled, isFalse);
    await open(tester, model);
    expect(find.text('Inventario no disponible.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester, model, enabled: true, role: UserRole.buyer);
    await tester.pumpWidget(const SizedBox());
    await open(tester, model, enabled: true, adminMode: true);
    expect(reads, 0);
    model.dispose();
  });

  testWidgets('lote no incorporado muestra saldo sin acciones', (tester) async {
    final model = ProductInventoryViewModel(
      productId: 'lot',
      journal: MemoryInventoryJournal(),
      sessionActive: () => true,
      receipt: (_, _) async => InventoryReceipt.absent,
      read: (_) async => _stock(10, incorporated: false),
      move: (_, _) async {},
    );
    await open(tester, model, enabled: true);
    expect(find.text('Producto pendiente de incorporación.'), findsOneWidget);
    expect(find.text('Añadir cantidad'), findsNothing);
    model.dispose();
  });

  testWidgets('operación pendiente y confirmación caben en pantalla estrecha', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 620);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final model = ProductInventoryViewModel(
      productId: 'lot',
      journal: MemoryInventoryJournal(),
      sessionActive: () => true,
      receipt: (_, _) async => InventoryReceipt.absent,
      read: (_) async => _stock(4),
      move: (_, _) async => throw TimeoutException('Sin respuesta'),
    );
    addTearDown(model.dispose);
    await open(tester, model, enabled: true);
    await tester.ensureVisible(find.text('Registrar pérdida'));
    await tester.tap(find.text('Registrar pérdida'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 210);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.text('La cantidad indicada se retirará del saldo como pérdida.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextFormField).first, '1,25');
    await tester.ensureVisible(find.byType(TextFormField).last);
    await tester.enterText(
      find.byType(TextFormField).last,
      'Pérdida de prueba',
    );
    await tester.tap(find.text('Confirmar movimiento'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('Operación pendiente de verificación'), findsOneWidget);
    expect(find.text('Registrar pérdida · −1,25 kg'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'agotado, confirmación de motivo, movimiento y saldo actualizado',
    (tester) async {
      double balance = 0;
      final model = ProductInventoryViewModel(
        productId: 'lot',
        journal: MemoryInventoryJournal(),
        sessionActive: () => true,
        receipt: (_, _) async => InventoryReceipt.absent,
        read: (_) async => _stock(balance),
        move: (_, movement) async {
          expect(movement.action, InventoryAction.entry);
          expect(movement.quantity, 2.5);
          balance = 2.5;
        },
      );
      await open(tester, model, enabled: true);
      expect(find.text('Agotado'), findsOneWidget);
      await tester.tap(find.text('Añadir cantidad'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '2,5');
      await tester.tap(find.text('Confirmar movimiento'));
      await tester.pumpAndSettle();
      expect(
        find.text('Ingresa un motivo de 1 a 500 caracteres.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField).last, 'Reposición');
      await tester.tap(find.text('Confirmar movimiento'));
      await tester.pumpAndSettle();
      expect(find.text('Cantidad disponible: 2,5 kg'), findsOneWidget);
      expect(find.text('Movimiento registrado.'), findsOneWidget);
      expect(find.text('Agotado'), findsNothing);
      model.dispose();
    },
  );
}
