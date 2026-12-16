import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/services/agro_vision_service.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/product_recognition_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/widgets/product_recognition_card.dart';

class _Products extends Fake implements ProductsViewModel {}

void main() {
  testWidgets(
    'muestra los datos y espera confirmación incluso con texto ampliado',
    (tester) async {
      final vm = ProductRecognitionViewModel(
        vision: AgroVisionService(),
        products: _Products(),
      );
      addTearDown(vm.dispose);
      vm.detected = const AgroProductoDetectado(
        nombreEspanol: 'Banano',
        etiquetaOriginal: 'banana',
        confianza: .9,
        categoriaSugerida: 'Frutas',
        descripcion: 'Banano fresco.',
      );
      String? applied;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: ProductRecognitionCard(
                  recognition: vm,
                  enabled: true,
                  categoryId: 18,
                  onApply: (name, category, description) {
                    applied = name;
                    expect(category, 18);
                    expect(description, 'Banano fresco.');
                  },
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Banano'), findsOneWidget);
      expect(find.text('Frutas'), findsOneWidget);
      expect(applied, isNull);
      await tester.tap(find.text('Usar esta sugerencia'));
      expect(applied, 'Banano');
      expect(tester.takeException(), isNull);
    },
  );
}
