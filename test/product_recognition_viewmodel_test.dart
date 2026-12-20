import 'dart:async';

import 'package:proyecto_agro/features/products/data/models/agricultural_category.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'package:proyecto_agro/core/services/agro_vision_service.dart';
import 'package:proyecto_agro/features/products/data/models/product_name_suggestion.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/product_recognition_viewmodel.dart';
import 'package:proyecto_agro/features/products/presentation/viewmodels/products_viewmodel.dart';

class _Vision extends AgroVisionService {
  final requests = <Completer<List<AgroProductoDetectado>>>[];

  @override
  Future<List<AgroProductoDetectado>> detectarProductoDesdeXFile(XFile image) {
    final request = Completer<List<AgroProductoDetectado>>();
    requests.add(request);
    return request.future;
  }
}

class _Products extends Fake implements ProductsViewModel {
  @override
  Future<void> loadCategories({bool force = false}) async {}

  @override
  Future<List<ProductNameSuggestion>> findRecognitionMatches(
    String name,
  ) async => const [
    ProductNameSuggestion(
      name: 'Banano',
      category: AgriculturalCategory(id: 18, name: 'Frutas'),
    ),
  ];
}

void main() {
  const banana = AgroProductoDetectado(
    nombreEspanol: 'Banano',
    etiquetaOriginal: 'Banano',
    confianza: 0.9,
    categoriaSugerida: 'Frutas',
  );

  test('una misma foto no inicia solicitudes duplicadas', () async {
    final vision = _Vision();
    final vm = ProductRecognitionViewModel(
      vision: vision,
      products: _Products(),
    );
    final photo = XFile('banano.jpg');

    vm.selectImage(photo);
    vm.selectImage(photo);
    expect(vision.requests, hasLength(1));

    vision.requests.single.complete([banana]);
    await Future<void>.delayed(Duration.zero);
    expect(vm.detected?.nombreEspanol, 'Banano');
    expect(vm.analyzing, isFalse);
    vm.dispose();
  });

  test('una respuesta vieja no reemplaza la foto más reciente', () async {
    final vision = _Vision();
    final vm = ProductRecognitionViewModel(
      vision: vision,
      products: _Products(),
    );

    vm.selectImage(XFile('primera.jpg'));
    vm.selectImage(XFile('segunda.jpg'));
    vision.requests.first.complete([banana]);
    await Future<void>.delayed(Duration.zero);
    expect(vm.analyzing, isTrue);
    expect(vm.detected, isNull);

    vision.requests.last.complete(const []);
    await Future<void>.delayed(Duration.zero);
    expect(vm.noProduct, isTrue);
    expect(vm.detected, isNull);
    vm.dispose();
  });

  test('quitar la foto invalida una identificación pendiente', () async {
    final vision = _Vision();
    final vm = ProductRecognitionViewModel(
      vision: vision,
      products: _Products(),
    );
    vm.selectImage(XFile('banano.jpg'));
    vm.selectImage(null);
    vision.requests.single.complete([banana]);
    await Future<void>.delayed(Duration.zero);
    expect(vm.detected, isNull);
    expect(vm.matches, isEmpty);
    expect(vm.analyzing, isFalse);
    expect(vm.errorMessage, isNull);
    vm.dispose();
  });

  test(
    'sin internet conserva la foto pendiente y permite reintentar',
    () async {
      final vision = _Vision();
      final vm = ProductRecognitionViewModel(
        vision: vision,
        products: _Products(),
      );
      vm.selectImage(XFile('banano.jpg'));
      vision.requests.single.completeError(
        const AgroVisionException('Sin conexión', offline: true),
      );
      await Future<void>.delayed(Duration.zero);
      expect(vm.offline, isTrue);
      expect(vm.hasPhoto, isTrue);
      expect(vm.photoValidated, isFalse);
      vm.retry();
      expect(vm.offline, isFalse);
      expect(vision.requests, hasLength(2));
      vision.requests.last.complete([]);
      await Future<void>.delayed(Duration.zero);
      vm.dispose();
    },
  );

  test(
    'una foto ajena permanece rechazada sin identificación utilizable',
    () async {
      final vision = _Vision();
      final vm = ProductRecognitionViewModel(
        vision: vision,
        products: _Products(),
      );
      vm.selectImage(XFile('vehiculo.jpg'));
      vision.requests.single.completeError(
        const AgroVisionException('Foto ajena', rejected: true),
      );
      await Future<void>.delayed(Duration.zero);
      expect(vm.rejected, isTrue);
      expect(vm.photoValidated, isFalse);
      expect(vm.detected, isNull);
      vm.selectImage(null);
      expect(vm.rejected, isFalse);
      expect(vm.hasPhoto, isFalse);
      vm.dispose();
    },
  );

  test('un error deja reintentar la misma foto', () async {
    final vision = _Vision();
    final vm = ProductRecognitionViewModel(
      vision: vision,
      products: _Products(),
    );

    vm.selectImage(XFile('banano.jpg'));
    vision.requests.single.completeError(
      const AgroVisionException('Servicio no disponible'),
    );
    await Future<void>.delayed(Duration.zero);
    expect(vm.errorMessage, 'Servicio no disponible');

    vm.retry();
    expect(vision.requests, hasLength(2));
    vision.requests.last.complete([banana]);
    await Future<void>.delayed(Duration.zero);
    expect(vm.errorMessage, isNull);
    expect(vm.detected?.nombreEspanol, 'Banano');
    vm.dispose();
  });

  test(
    'solo el contrato validado habilita la foto con coincidencia del catálogo',
    () async {
      for (final validated in [false, true]) {
        final vision = _Vision();
        final vm = ProductRecognitionViewModel(
          vision: vision,
          products: _Products(),
        );
        vm.selectImage(XFile('banano.jpg'));
        vision.requests.single.complete([
          AgroProductoDetectado(
            nombreEspanol: 'Banano',
            etiquetaOriginal: 'Banano',
            confianza: .95,
            serverValidated: validated,
          ),
        ]);
        await Future<void>.delayed(Duration.zero);
        expect(vm.photoValidated, validated);
        vm.dispose();
      }
    },
  );
}
