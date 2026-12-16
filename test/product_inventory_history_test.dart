import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:proyecto_agro/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:proyecto_agro/features/products/data/models/product_inventory.dart';
import 'package:proyecto_agro/features/products/data/models/product_inventory_history.dart';
import 'package:proyecto_agro/features/products/data/models/product_unit.dart';
import 'package:proyecto_agro/features/products/data/services/product_inventory_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/product_inventory_history_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/product_inventory_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_inventory_history_view.dart';
import 'package:proyecto_agro/features/products/presentation/views/product_inventory_view.dart';

import 'inventory_test_support.dart';

// Sesiones y respuestas sintéticas para validar el contrato y la navegación.
class _Auth extends ChangeNotifier implements AuthViewModel {
  _Auth(this.selectedRole, {this.isAdminProducerMode = false});
  @override
  final UserRole selectedRole;
  @override
  final bool isAdminProducerMode;
  String userId = 'owner';

  void switchAccount(String id) {
    userId = id;
    notifyListeners();
  }

  @override
  User get currentUser => User(
    id: userId,
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '',
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProductInventory _stock({bool incorporated = true, double? organic}) =>
    ProductInventory(
      productId: 'lot',
      quantity: 0,
      unit: ProductUnit.kg,
      incorporated: incorporated,
      organicQuantity: organic,
    );

Map<String, dynamic> _row(String id, {String type = 'destino_organico'}) => {
  'id_movimiento': id,
  'tipo': type,
  'unidad_medida': 'kg',
  'cantidad': 3.25,
  'saldo_anterior': 3.25,
  'saldo_posterior': 0,
  'registrado_en': '2026-12-02T12:15:00Z',
  'motivo': 'Destino de la cosecha',
};

Map<String, dynamic> _sale(String id) => {
  ..._row(id, type: 'venta_externa'),
  'canal': 'feria',
  'precio_unitario': '2.1234',
  'importe': '6.90',
  'origen_importe': 'calculado',
  'fecha_efectiva': '2026-12-01',
  'observacion': 'Venta en la feria',
  'id_original': null,
};

InventoryHistoryPage _page(String id, {String? next}) =>
    InventoryHistoryPage([InventoryHistoryItem.fromMap(_row(id))], next);

Widget _app(Widget child, _Auth auth) =>
    ChangeNotifierProvider<AuthViewModel>.value(
      value: auth,
      child: MaterialApp(home: child),
    );

void main() {
  test('envía filtros, UTC y cursor bigint sin redondear', () async {
    const cursor = '9007199254740993';
    final service = ProductInventoryService.withRpc((rpc, args) async {
      expect(rpc, 'agro_listar_movimientos_inventario_v2');
      expect(args, {
        'p_producto': 'lot',
        'p_tipos': ['ajuste_positivo', 'ajuste_negativo'],
        'p_desde': '2026-12-01T00:00:00.000Z',
        'p_hasta': '2026-12-02T00:00:00.000Z',
        'p_antes_de': cursor,
      });
      return {
        'movimientos': [_row('9007199254740992', type: 'ajuste_negativo')],
        'cursor': null,
      };
    });
    final page = await service.history(
      'lot',
      InventoryHistoryFilter.adjustments,
      DateTime.utc(2026, 12, 1),
      DateTime.utc(2026, 12, 2),
      cursor,
    );
    final item = page.items.single;
    expect(item.id, '9007199254740992');
    expect(item.type, InventoryMovementType.decrease);
    expect(item.quantity, 3.25);
    expect(page.cursor, isNull);
  });

  test('convierte metadatos V2, nulidad, cero y correcciones', () {
    const original = '9007199254740997';
    final rows = [
      _sale(original),
      {..._sale('8'), 'precio_unitario': null, 'importe': null},
      {..._sale('7'), 'precio_unitario': '0', 'importe': '0.00'},
      for (final (id, quantity, balance) in [
        ('6', 1.25, 1.25),
        ('5', 2.0, 3.25),
      ])
        {
          ..._row(id, type: 'correccion_venta_externa'),
          'cantidad': quantity,
          'saldo_posterior': balance,
          'id_original': original,
          'importe': '2.65',
          'origen_importe': 'reversion',
        },
    ];
    final page = InventoryHistoryPage.fromMap({
      'movimientos': rows,
      'cursor': '5',
    });
    final items = page.items;
    expect(items.first.external!.unitPrice, '2.1234');
    expect(items.first.external!.effectiveDate, DateTime.utc(2026, 12, 1));
    expect(items.first.external!.channel, 'feria');
    expect(items[1].external!.unitPrice, isNull);
    expect(items[1].external!.amount, isNull);
    expect(items[2].external!.unitPrice, '0');
    expect(items[2].external!.amount, '0.00');
    expect(items.skip(3).map((item) => item.external!.originalId), [
      original,
      original,
    ]);
    expect(items.skip(3).map((item) => item.type.sign), ['+', '+']);
    expect(items.skip(3).map((item) => item.quantity), [1.25, 2.0]);
    expect(page.cursor, '5');
  });

  test(
    'conserva los campos comunes de tipos futuros sin inferir su efecto',
    () {
      final item = InventoryHistoryItem.fromMap({
        ..._sale('11'),
        'tipo': 'movimiento_futuro',
      });
      expect(item.type, InventoryMovementType.unknown);
      expect(item.typeCode, 'movimiento_futuro');
      expect(item.type.sign, isEmpty);
      expect(item.previousBalance, 3.25);
      expect(item.balance, 0);
      expect(item.external, isNull);
    },
  );

  test('envía filtros V2 de venta y corrección por separado', () async {
    for (final (filter, type) in [
      (InventoryHistoryFilter.externalSales, 'venta_externa'),
      (InventoryHistoryFilter.externalCorrections, 'correccion_venta_externa'),
    ]) {
      final service = ProductInventoryService.withRpc((rpc, args) async {
        expect(rpc, 'agro_listar_movimientos_inventario_v2');
        expect(args, {
          'p_producto': 'lot',
          'p_tipos': [type],
        });
        return {'movimientos': [], 'cursor': null};
      });
      final page = await service.history('lot', filter, null, null, null);
      expect(page.items, isEmpty);
    }
  });

  test('distingue liberación, entrega y pérdida sobre una reserva', () {
    // Solo la liberación modifica el saldo libre en el historial.
    for (final (tipo, esperado, posterior) in [
      ('liberacion_reserva', InventoryMovementType.reservationRelease, 6),
      ('entrega_reserva', InventoryMovementType.reservationDelivery, 4),
      ('perdida_reservada', InventoryMovementType.reservationLoss, 4),
    ]) {
      final item = InventoryHistoryItem.fromMap({
        ..._row('12'),
        'tipo': tipo,
        'cantidad': 2,
        'saldo_anterior': 4,
        'saldo_posterior': posterior,
      });
      expect(item.type, esperado);
      expect(item.type.sign, posterior == 6 ? '+' : '');
      expect(item.balance, posterior);
      expect(item.external, isNull);
    }
  });

  const missingV2 = PostgrestException(
    code: 'PGRST202',
    message:
        'Could not find the function public.'
        'agro_listar_movimientos_inventario_v2(p_producto) in the schema cache',
  );

  test('reutiliza filtros y cursor en V1 si V2 falta del esquema', () async {
    final calls = <String>[];
    final service = ProductInventoryService.withRpc((rpc, args) async {
      calls.add(rpc);
      expect(args, {
        'p_producto': 'lot',
        'p_tipos': ['ajuste_positivo', 'ajuste_negativo'],
        'p_desde': '2026-12-01T00:00:00.000Z',
        'p_antes_de': '9007199254740993',
      });
      if (calls.length == 1) throw missingV2;
      return {
        'movimientos': [_row('9007199254740992', type: 'ajuste_negativo')],
        'cursor': '9007199254740992',
      };
    });
    final page = await service.history(
      'lot',
      InventoryHistoryFilter.adjustments,
      DateTime.utc(2026, 12, 1),
      null,
      '9007199254740993',
    );
    expect(page.cursor, '9007199254740992');
    expect(page.items.single.type, InventoryMovementType.decrease);
    expect(calls, [
      'agro_listar_movimientos_inventario_v2',
      'agro_listar_movimientos_inventario',
    ]);
  });

  test('los filtros externos requieren V2', () async {
    final service = ProductInventoryService.withRpc((rpc, _) async {
      expect(rpc, 'agro_listar_movimientos_inventario_v2');
      throw missingV2;
    });
    await expectLater(
      service.history(
        'lot',
        InventoryHistoryFilter.externalSales,
        null,
        null,
        null,
      ),
      throwsA(isA<InventoryException>()),
    );
  });

  test('distingue errores de V2 sin volver a V1 ni devolver vacío', () async {
    for (final (failure, message) in [
      (
        const PostgrestException(message: 'privado', code: 'PGRST202'),
        'servidor',
      ),
      (const PostgrestException(message: 'privado', code: '42883'), 'servidor'),
      (
        const PostgrestException(message: 'privado', code: 'PGRST301'),
        'permiso',
      ),
      (const PostgrestException(message: 'privado', code: '22023'), 'filtros'),
      (TimeoutException('privado'), 'tardó'),
      (
        const PostgrestException(message: 'privado', code: '0A000'),
        'Actualiza Agro+',
      ),
      (
        const PostgrestException(message: 'privado', code: '42501'),
        'No tienes permiso',
      ),
      (http.ClientException('privado'), 'Revisa tu conexión'),
    ]) {
      final calls = <String>[];
      final service = ProductInventoryService.withRpc((rpc, args) async {
        calls.add(rpc);
        throw failure;
      });
      await expectLater(
        service.history('lot', InventoryHistoryFilter.all, null, null, null),
        throwsA(
          isA<InventoryException>()
              .having((error) => error.message, 'mensaje', contains(message))
              .having(
                (error) => error.message,
                'privacidad',
                isNot(contains('privado')),
              ),
        ),
      );
      expect(calls, ['agro_listar_movimientos_inventario_v2']);
    }
  });

  test('ignora respuestas obsoletas y conserva el saldo al paginar', () async {
    final delayed = Completer<InventoryHistoryPage>();
    var stockReads = 0;
    final model = ProductInventoryHistoryViewModel(
      readStock: () async {
        stockReads++;
        return _stock();
      },
      readHistory: (filter, _, _, cursor) async {
        if (filter == InventoryHistoryFilter.all) return delayed.future;
        return cursor == null ? _page('9', next: '9') : _page('7');
      },
    );
    addTearDown(model.dispose);
    final opening = model.refresh();
    await Future<void>.delayed(Duration.zero);
    await model.selectFilter(InventoryHistoryFilter.organic);
    delayed.complete(_page('10'));
    await opening;
    await model.more();
    expect(model.items.map((item) => item.id), ['9', '7']);
    expect(model.stock?.quantity, 0);
    expect(stockReads, 2);
    expect(model.cursor, isNull);
  });

  test('el saldo vigente no depende del movimiento filtrado', () async {
    final model = ProductInventoryHistoryViewModel(
      readStock: () async => _stock(),
      readHistory: (_, _, _, _) async => InventoryHistoryPage([
        InventoryHistoryItem.fromMap({
          ..._row('4', type: 'entrada'),
          'saldo_posterior': 6.25,
        }),
      ], null),
    );
    addTearDown(model.dispose);
    await model.selectFilter(InventoryHistoryFilter.entries);
    expect(model.items.single.balance, 6.25);
    expect(model.stock?.quantity, 0);
    expect(model.stock?.depleted, isTrue);
  });

  testWidgets('navega desde Inventario y expande el movimiento orgánico', (
    tester,
  ) async {
    final auth = _Auth(UserRole.producer);
    final inventory = ProductInventoryViewModel(
      productId: 'lot',
      journal: MemoryInventoryJournal(),
      sessionActive: () => true,
      receipt: (_, _) async => InventoryReceipt.absent,
      read: (_) async => _stock(organic: 3.25),
      move: (_, _) async => throw StateError('Solo lectura'),
    );
    addTearDown(auth.dispose);
    addTearDown(inventory.dispose);
    await tester.pumpWidget(
      _app(
        ProductInventoryView(
          productName: 'Tomate',
          ownerId: 'owner',
          enabled: true,
          model: inventory,
          historyBuilder: (_) => ProductInventoryHistoryView(
            productName: 'Tomate',
            phaseName: 'Aprovechamiento orgánico',
            ownerId: 'owner',
            enabled: true,
            createModel: () => ProductInventoryHistoryViewModel(
              readStock: () async => _stock(organic: 3.25),
              readHistory: (_, _, _, _) async => _page('4'),
            ),
          ),
        ),
        auth,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(find.text('Saldo actual: 0 kg'), findsOneWidget);
    expect(find.text('Destinado a orgánico: 3,25 kg'), findsOneWidget);
    final movement = find.text('Aprovechamiento orgánico · −3,25 kg');
    await tester.ensureVisible(movement);
    await tester.tap(movement);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Destino de la cosecha'));
    expect(
      find.text('Saldo anterior: 3,25 kg\nSaldo posterior: 0 kg'),
      findsOneWidget,
    );
  });

  // Aislar el historial en una aplicación que conserva el idioma predeterminado.
  Future<void> openHistory(
    WidgetTester tester,
    ProductInventoryHistoryViewModel model,
  ) async {
    final auth = _Auth(UserRole.producer);
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      _app(
        ProductInventoryHistoryView(
          productName: 'Mora',
          phaseName: 'Venta directa',
          ownerId: 'owner',
          enabled: true,
          createModel: () => model,
        ),
        auth,
      ),
    );
    await tester.pumpAndSettle();
  }

  // Simular el transporte en UTC de dos registros contiguos a la medianoche.
  testWidgets('HAB-06.2 distingue ambos lados de la medianoche local', (
    tester,
  ) async {
    final before = DateTime(2026, 11, 30, 23, 59);
    final after = DateTime(2026, 12, 1, 0, 1);
    await openHistory(
      tester,
      ProductInventoryHistoryViewModel(
        readStock: () async => _stock(),
        readHistory: (_, _, _, _) async => InventoryHistoryPage.fromMap({
          'movimientos': [
            for (final (id, instant) in [('2', after), ('1', before)])
              {..._row(id), 'registrado_en': instant.toUtc().toIso8601String()},
          ],
          'cursor': null,
        }),
      ),
    );
    final context = tester.element(find.text('Intervalo de fechas'));
    expect(Localizations.localeOf(context), const Locale('es', 'EC'));
    final format = MaterialLocalizations.of(context);
    for (final (instant, month) in [(before, 'nov'), (after, 'dic')]) {
      final day = format.formatMediumDate(instant);
      expect(day.toLowerCase(), contains(month));
      final time = format.formatTimeOfDay(TimeOfDay.fromDateTime(instant));
      expect(
        find.textContaining('$day $time\nSaldo posterior'),
        findsOneWidget,
      );
    }
  });

  // El diálogo se abre en el navegador raíz, fuera del árbol del historial.
  testWidgets('HAB-06.2 calendario en español y fin exclusivo local', (
    tester,
  ) async {
    DateTime? start;
    DateTime? until;
    await openHistory(
      tester,
      ProductInventoryHistoryViewModel(
        readStock: () async => _stock(),
        readHistory: (_, from, to, _) async {
          start = from;
          until = to;
          return const InventoryHistoryPage([], null);
        },
      ),
    );
    final interval = find.text('Intervalo de fechas');
    final format = MaterialLocalizations.of(tester.element(interval));
    final root = tester.element(find.byType(ProductInventoryHistoryView));
    expect(Localizations.localeOf(root).languageCode, 'en');
    await tester.tap(interval);
    await tester.pumpAndSettle();
    final dialog = tester.element(find.byType(DateRangePickerDialog));
    expect(Localizations.localeOf(dialog), const Locale('es', 'EC'));
    expect(find.text('Guardar'), findsOneWidget);
    expect(
      MaterialLocalizations.of(dialog).formatMonthYear(DateTime(2026, 12)),
      contains('diciembre'),
    );
    final first = DateTime(2025, 12, 30);
    final last = DateTime(2025, 12, 31);
    Navigator.of(dialog).pop(DateTimeRange(start: first, end: last));
    await tester.pumpAndSettle();
    expect(start, first);
    expect(until, DateTime(2026, 1, 1));
    expect(
      find.text(
        '${format.formatCompactDate(first)} – ${format.formatCompactDate(last)}',
      ),
      findsOneWidget,
    );
  });

  testWidgets('presenta carga, error, vacío y legado', (tester) async {
    final auth = _Auth(UserRole.producer);
    var incorporated = true;
    var attempt = 0;
    final pending = Completer<InventoryHistoryPage>();
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      _app(
        ProductInventoryHistoryView(
          productName: 'Tomate',
          phaseName: 'Venta directa',
          ownerId: 'owner',
          enabled: true,
          createModel: () => ProductInventoryHistoryViewModel(
            readStock: () async => _stock(incorporated: incorporated),
            readHistory: (_, _, _, _) async {
              attempt++;
              if (attempt == 1) return pending.future;
              return const InventoryHistoryPage([], null);
            },
          ),
        ),
        auth,
      ),
    );
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    pending.completeError(const InventoryException('Consulta no disponible.'));
    await tester.pumpAndSettle();
    expect(find.text('Consulta no disponible.'), findsOneWidget);
    await tester.tap(find.text('Actualizar historial'));
    await tester.pumpAndSettle();
    expect(find.text('No hay movimientos para estos filtros.'), findsOneWidget);
    incorporated = false;
    await tester.tap(find.text('Actualizar historial'));
    await tester.pumpAndSettle();
    expect(find.text('Producto pendiente de incorporación.'), findsOneWidget);
    expect(attempt, 2);
  });

  testWidgets('muestra metadatos y referencia en pantalla estrecha', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final auth = _Auth(UserRole.producer);
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      _app(
        ProductInventoryHistoryView(
          productName: 'Tomate',
          phaseName: 'Venta directa',
          ownerId: 'owner',
          enabled: true,
          createModel: () => ProductInventoryHistoryViewModel(
            readStock: () async => _stock(),
            readHistory: (_, _, _, _) async => InventoryHistoryPage.fromMap({
              'movimientos': [
                _sale('9007199254740997'),
                {
                  ..._row('6', type: 'correccion_venta_externa'),
                  'cantidad': 1.25,
                  'saldo_posterior': 1.25,
                  'id_original': '9007199254740997',
                  'importe': '0.00',
                  'origen_importe': 'reversion',
                },
              ],
              'cursor': null,
            }),
          ),
        ),
        auth,
      ),
    );
    await tester.pumpAndSettle();
    final sale = find.text('Venta externa · −3,25 kg');
    await tester.scrollUntilVisible(sale, 100);
    await tester.tap(sale);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Precio unitario: USD 2,1234'),
      80,
    );
    expect(find.text('Canal: Feria'), findsOneWidget);
    // La fecha efectiva es un día civil y no admite desplazamientos horarios.
    final format = MaterialLocalizations.of(
      tester.element(find.text('Canal: Feria')),
    );
    expect(
      find.text(
        'Fecha efectiva: ${format.formatMediumDate(DateTime(2026, 12, 1))}',
      ),
      findsOneWidget,
    );
    expect(find.text('Importe calculado: USD 6,90'), findsOneWidget);
    final correction = find.text('Corrección de venta externa · +1,25 kg');
    await tester.scrollUntilVisible(correction, 100);
    await tester.tap(correction);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Venta original: #9007199254740997'),
      100,
    );
    expect(find.text('Importe revertido: USD 0,00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('descarta una respuesta privada al cambiar de cuenta', (
    tester,
  ) async {
    final auth = _Auth(UserRole.producer);
    final pending = Completer<InventoryHistoryPage>();
    var historyReads = 0;
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      _app(
        ProductInventoryHistoryView(
          productName: 'Tomate',
          phaseName: 'Venta directa',
          ownerId: 'owner',
          enabled: true,
          createModel: () => ProductInventoryHistoryViewModel(
            readStock: () async => _stock(),
            readHistory: (_, _, _, _) {
              historyReads++;
              return pending.future;
            },
          ),
        ),
        auth,
      ),
    );
    await tester.pump();
    expect(historyReads, 1);
    auth.switchAccount('otro');
    pending.complete(
      InventoryHistoryPage([InventoryHistoryItem.fromMap(_sale('10'))], null),
    );
    await tester.pumpAndSettle();
    expect(find.text('Historial no disponible.'), findsOneWidget);
    expect(find.textContaining('Venta externa'), findsNothing);
    auth.switchAccount('owner');
    await tester.pumpAndSettle();
    expect(find.text('Historial no disponible.'), findsOneWidget);
    expect(historyReads, 1);
  });

  testWidgets(
    'bandera apagada y rol administrativo impiden iniciar consultas',
    (tester) async {
      final producer = _Auth(UserRole.producer);
      final admin = _Auth(UserRole.admin, isAdminProducerMode: true);
      addTearDown(producer.dispose);
      addTearDown(admin.dispose);
      for (final (auth, enabled) in [(producer, false), (admin, true)]) {
        await tester.pumpWidget(
          _app(
            ProductInventoryHistoryView(
              key: ValueKey(auth.selectedRole),
              productName: 'Tomate',
              phaseName: 'Venta directa',
              ownerId: 'owner',
              enabled: enabled,
              createModel: () => throw StateError('No debe consultar'),
            ),
            auth,
          ),
        );
        expect(find.text('Historial no disponible.'), findsOneWidget);
      }
      expect(inventoryEnabled, isFalse);
    },
  );
}
