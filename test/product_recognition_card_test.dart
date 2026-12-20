import 'package:proyecto_agro/features/products/data/models/agricultural_category.dart';
import 'package:proyecto_agro/features/products/data/models/product_name_suggestion.dart';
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
      vm.matches = const [
        ProductNameSuggestion(
          name: 'Banano',
          category: AgriculturalCategory(id: 18, name: 'Frutas'),
        ),
      ];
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
      expect(find.text('Banano'), findsNWidgets(2));
      expect(find.text('Frutas'), findsOneWidget);
      expect(applied, isNull);
      await tester.tap(find.text('Banano').last);
      expect(applied, 'Banano');
      expect(tester.takeException(), isNull);
    },
  );
}
