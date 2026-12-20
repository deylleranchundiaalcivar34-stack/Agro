import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/unified_negotiation_details.dart';
import 'package:proyecto_agro/features/products/data/models/direct_purchase.dart';

void main() {
  testWidgets(
    'las versiones conservan sus importes y solo la vigente ofrece acciones',
    (tester) async {
      final deal = CommercialNegotiation.fromMap({
        'id_negociacion': 'negociacion',
        'id_conversacion': 'sala',
        'id_producto': 'tomate',
        'origen': 'negociada',
        'estado': 'pendiente',
        'id_propuesta_actual': 'p2',
        'puede_evaluar_aceptacion': true,
        'propuestas': [
          for (final version in [1, 2])
            {
              'id_propuesta': 'p$version',
              'version': version,
              'unidad': 'kg',
              'cantidad': '2.5',
              'precio_unitario': version == 1 ? '3' : '4',
              'total': version == 1 ? '7.50' : '10.00',
              'moneda': 'USD',
              'estado': version == 1 ? 'sustituida' : 'pendiente',
              'id_autor': version == 1 ? 'comprador' : 'productor',
            },
        ],
      });
      final actions = <String>[];
      Future<void> showFor(String account, {bool writable = true}) =>
          tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CommercialProposalHistory(
                  deal: deal,
                  account: account,
                  canOffer: true,
                  writable: writable,
                  onAction: (action, proposal) =>
                      actions.add('$action:${proposal.id}'),
                ),
              ),
            ),
          );

      await showFor('comprador');
      expect(deal.chatId, 'sala');
      expect(find.text('Total 7.50 USD'), findsNothing);
      expect(find.text('Total 10.00 USD'), findsOneWidget);
      expect(find.text('Aceptar propuesta'), findsOneWidget);
      expect(find.text('Rechazar propuesta'), findsOneWidget);
      expect(find.text('Contraofertar'), findsOneWidget);
      expect(find.text('Cancelar propuesta'), findsNothing);
      await tester.tap(find.text('Historial de negociación (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Total 7.50 USD'), findsOneWidget);
      expect(find.text('Sustituida por contraoferta'), findsNothing);
      expect(
        find.textContaining('Sustituida por contraoferta'),
        findsOneWidget,
      );
      await tester.tap(find.text('Aceptar propuesta'));
      expect(actions, ['aceptar:p2']);

      await showFor('productor');
      expect(find.text('Aceptar propuesta'), findsNothing);
      expect(find.text('Cancelar propuesta'), findsOneWidget);
      await showFor('tercero', writable: false);
      expect(find.text('Aceptar propuesta'), findsNothing);
      expect(find.text('Contraofertar'), findsNothing);
      expect(find.text('Cancelar propuesta'), findsNothing);
    },
  );
}
