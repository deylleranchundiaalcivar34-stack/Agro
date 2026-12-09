import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/chat/data/repositories/canonical_purchases_repository.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/canonical_purchase_card.dart';

void main() {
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
                  onAction: actions.add,
                ),
              ),
            ),
          );
      await asUser('beto');
      expect(find.text('Mango'), findsOneWidget);
      expect(find.text('Precio unitario: 3.125 USD'), findsOneWidget);
      expect(find.text('Total: 6.25 USD'), findsOneWidget);
      expect(find.text('Pendiente'), findsOneWidget);
      expect(find.textContaining('09/12/2026 · 10:00'), findsOneWidget);
      expect(find.text('Cancelar solicitud'), findsNothing);
      expect(find.text('Rechazar compra'), findsOneWidget);
      await tester.tap(find.text('Aceptar compra'));
      expect(actions, ['aceptar']);

      await asUser('ana');
      expect(find.text('Aceptar compra'), findsNothing);
      expect(find.text('Cancelar solicitud'), findsOneWidget);
      await asUser('tercero');
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      await asUser('beto', status: 'aceptada');
      expect(find.text('Acuerdo comercial aceptado'), findsOneWidget);
      expect(find.text('Total acordado: 6.25 USD'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    },
  );
}
