import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/chat/data/models/unified_chat.dart';
import 'package:proyecto_agro/features/chat/data/repositories/canonical_purchases_repository.dart';
import 'package:proyecto_agro/features/chat/data/repositories/chat_orders_repository.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/canonical_purchase_card.dart';

// Con PED-01 activo, la tarjeta consulta el acuerdo sin usar almacenamiento nativo.
class _PausedOrders extends Fake implements ChatOrdersRepository {
  @override
  Stream<Map<String, dynamic>> watch(String account, String deal) =>
      const Stream.empty();

  @override
  Future<Map<String, dynamic>?> recover(String account, String deal) async =>
      null;

  @override
  Future<Map<String, dynamic>?> pending(String account, String deal) async =>
      null;

  @override
  Future<Map<String, dynamic>> read(String account, String deal) async => {
    'estado_acuerdo': 'aceptada',
    'acciones': [],
    'motivo_confirmacion': 'operacion_pausada',
  };
}

void main() {
  testWidgets(
    'contraoferta compacta conserva referencia e historial en 320 px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final row = <String, dynamic>{
        'id_negociacion': 'compra',
        'id_conversacion': 'sala',
        'id_producto': 'tomate',
        'id_comprador': 'ana',
        'id_productor': 'beto',
        'nombre_producto_publicado': 'Tomate de cosecha',
        'creado_en': '2026-12-09T15:00:00Z',
        'origen': 'precio_publicado',
        'estado': 'pendiente',
        'id_propuesta_actual': 'p2',
        'propuestas': [
          for (final v in [1, 2])
            {
              'id_propuesta': 'p$v',
              'version': v,
              'unidad': 'kg',
              'cantidad': '2',
              'precio_unitario': v == 1 ? '3' : '4',
              'total': v == 1 ? '6.00' : '8.00',
              'moneda': 'USD',
              'estado': v == 1 ? 'sustituida' : 'pendiente',
              'id_autor': v == 1 ? 'ana' : 'beto',
            },
        ],
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CanonicalPurchaseCard(
                purchase: CanonicalPurchase(row, null),
                account: 'ana',
                onAction: (_) {},
                onCounterOffer: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Contraoferta recibida'), findsOneWidget);
      expect(find.text('Precio publicado: 3.00 USD/kg'), findsOneWidget);
      expect(find.text('Total 8.00 USD'), findsOneWidget);
      expect(find.text('Total 6.00 USD'), findsNothing);
      await tester.tap(find.text('Contraofertar'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.textContaining('Propuesta recibida: 2 kg'), findsOneWidget);
      expect(find.text('Precio publicado: 3.00 USD/kg'), findsNWidgets(2));
      expect(find.byType(TextFormField), findsNWidgets(2));
      await tester.tap(find.text('Volver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver historial (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Total 6.00 USD'), findsOneWidget);
      expect(find.text('Aceptar'), findsOneWidget);
      expect(find.text('Propuesta reemplazada'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  test('las acciones siguen al receptor de la propuesta vigente', () {
    CanonicalPurchase purchase(String status, {String author = 'beto'}) =>
        CanonicalPurchase({
          'id_negociacion': 'compra',
          'id_conversacion': 'sala',
          'id_producto': 'mango',
          'id_comprador': 'ana',
          'id_productor': 'beto',
          'nombre_producto_publicado': 'Mango',
          'creado_en': '2026-12-09T15:00:00Z',
          'origen': 'precio_publicado',
          'estado': status,
          'id_propuesta_actual': 'nueva',
          'propuestas': [
            for (final id in ['anterior', 'nueva'])
              {
                'id_propuesta': id,
                'version': id == 'nueva' ? 2 : 1,
                'unidad': 'kg',
                'cantidad': '2',
                'precio_unitario': '3',
                'total': '6',
                'moneda': 'USD',
                'estado': id == 'nueva' ? 'pendiente' : 'sustituida',
                'id_autor': id == 'nueva' ? author : 'ana',
              },
          ],
        }, null);
    expect(purchase('pendiente').actionsFor('ana'), [
      'aceptar',
      'rechazar',
      'contraofertar',
    ]);
    expect(purchase('pendiente').actionsFor('beto'), ['cancelar']);
    expect(purchase('pendiente', author: 'ana').actionsFor('beto'), [
      'aceptar',
      'rechazar',
      'contraofertar',
    ]);
    expect(purchase('aceptada').actionsFor('ana'), isEmpty);
    expect(purchase('pendiente').actionsFor('tercero'), isEmpty);
  });
  testWidgets(
    'la compra muestra el precio congelado y las acciones por participante',
    (tester) async {
      final purchaseData = <String, dynamic>{
        'id_negociacion': 'compra',
        'id_conversacion': 'sala',
        'id_producto': 'mango',
        'id_comprador': 'ana',
        'id_productor': 'beto',
        'nombre_producto_publicado': 'Mango',
        'creado_en': '2026-12-09T15:00:00Z',
        'origen': 'precio_publicado',
        'estado': 'pendiente',
        'id_propuesta_actual': 'precio',
        'propuestas': [
          {
            'id_propuesta': 'precio',
            'version': 1,
            'unidad': 'unidad',
            'cantidad': '2',
            'precio_unitario': '3.125',
            'total': '6.25',
            'moneda': 'USD',
            'estado': 'pendiente',
            'id_autor': 'ana',
          },
        ],
      };
      final actions = <String>[];
      Future<void> asUser(String account, {String status = 'pendiente'}) =>
          tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CanonicalPurchaseCard(
                  purchase: CanonicalPurchase({
                    ...purchaseData,
                    'estado': status,
                  }, null),
                  account: account,
                  ordersRepository: _PausedOrders(),
                  onAction: actions.add,
                ),
              ),
            ),
          );
      await asUser('beto');
      expect(find.text('Mango'), findsOneWidget);
      expect(find.text('Precio propuesto: 3.125 USD/unidades'), findsOneWidget);
      expect(find.text('Total 6.25 USD'), findsOneWidget);
      expect(find.text('Pendiente'), findsOneWidget);
      expect(find.textContaining('09/12/2026 · 10:00'), findsOneWidget);
      expect(find.text('Cancelar solicitud'), findsNothing);
      expect(find.text('Rechazar'), findsOneWidget);
      await tester.tap(find.text('Aceptar'));
      expect(actions, ['aceptar']);

      await asUser('ana');
      expect(find.text('Aceptar'), findsNothing);
      expect(find.text('Cancelar solicitud'), findsOneWidget);
      await asUser('tercero');
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      await asUser('beto', status: 'aceptada');
      await tester.pumpAndSettle();
      expect(
        find.text('La confirmación de pedidos está temporalmente pausada.'),
        ped01Enabled ? findsOneWidget : findsNothing,
      );
      expect(find.text('Acuerdo comercial aceptado'), findsOneWidget);
      expect(find.text('Total 6.25 USD'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    },
  );
}
