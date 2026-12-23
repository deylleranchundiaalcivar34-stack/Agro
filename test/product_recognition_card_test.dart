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
      var kept = false;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: ProductRecognitionCard(
                  recognition: vm,
                  enabled: true,
                  currentName: 'Mora',
                  currentCategory: 18,
                  onKeep: () => kept = true,
                  onApply: (name, category, description) {
                    applied = name;
                    expect(category, 18);
                    expect(description, isNull);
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
      expect(find.textContaining('Tu selección “Mora”'), findsOneWidget);
      await tester.ensureVisible(find.text('Conservar selección'));
      await tester.tap(find.text('Conservar selección'));
      expect(kept, isTrue);
      expect(applied, isNull);
      await tester.ensureVisible(find.text('Usar sugerencia'));
      await tester.tap(find.text('Usar sugerencia'));
      expect(applied, 'Banano');
      expect(tester.takeException(), isNull);
    },
  );
}
