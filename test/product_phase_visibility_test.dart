import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/widgets/agro_ui.dart';
import 'package:proyecto_agro/features/products/data/models/agricultural_product.dart';
import 'package:proyecto_agro/features/products/data/models/product_phase.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_status_badge.dart';

AgriculturalProduct lot(String phase, {DateTime? estimated}) =>
    AgriculturalProduct(
      id: 'lot',
      producerId: 'producer',
      categoryId: 1,
      phaseId: 1,
      name: 'Mora',
      availableQuantity: 5,
      unitPrice: 2,
      isPublished: true,
      categoryName: 'Frutas',
      phaseName: phase,
      estimatedHarvestDate: estimated,
    );

void main() {
  test(
    'Preventa anuncia una fecha estimada y nunca disponibilidad inmediata',
    () {
      final product = lot('Preventa', estimated: DateTime(2030, 1, 15));
      expect(product.publicQuantityLabel, 'Cantidad anunciada');
      expect(product.phaseNotice, contains('15/01/2030'));
      expect(product.phaseNotice, contains('No disponible de inmediato'));
      expect(lot('Preventa').phaseNotice, contains('por confirmar'));
    },
  );
  test(
    'las fases comerciales y orgánica no certifican un destino alimentario',
    () {
      expect(lot('Venta directa').publicQuantityLabel, 'Cantidad publicada');
      expect(lot('Venta directa').phaseNotice, contains('por confirmar'));
      expect(
        lot('Canales alternativos').phaseNotice,
        contains('Aptitud de uso por confirmar'),
      );
      expect(
        lot('Aprovechamiento orgánico').phaseNotice,
        contains('No se anuncia para consumo'),
      );
      expect(
        ProductPhase.alternativeChannels.matches(' CANALES ALTERNATIVOS '),
        true,
      );
      expect(ProductPhase.presale.matches('Venta directa'), false);
    },
  );
  testWidgets(
    'Canales alternativos usa un indicador discreto diferente de Venta directa',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ProductStatusBadge('Venta directa'),
                ProductStatusBadge('Canales alternativos'),
              ],
            ),
          ),
        ),
      );
      final tags = tester.widgetList<AgroTag>(find.byType(AgroTag)).toList();
      expect(tags.first.muted, false);
      expect(tags.last.muted, true);
      expect(find.text('Canales alternativos'), findsOneWidget);
    },
  );
}
