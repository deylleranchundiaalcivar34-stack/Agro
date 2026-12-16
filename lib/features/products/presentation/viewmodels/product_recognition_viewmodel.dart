import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/services/agro_vision_service.dart';
import '../../data/models/product_name_suggestion.dart';
import 'products_viewmodel.dart';

/// Estado del reconocimiento de la foto actual del formulario.
class ProductRecognitionViewModel extends ChangeNotifier {
  ProductRecognitionViewModel({
    required AgroVisionService vision,
    required ProductsViewModel products,
  }) : _vision = vision,
       _products = products;

  final AgroVisionService _vision;
  final ProductsViewModel _products;
  int _generation = 0;
  String? _imagePath;
  XFile? _image;
  bool _disposed = false;

  bool analyzing = false;
  bool noProduct = false;
  String? errorMessage;
  AgroProductoDetectado? detected;
  List<ProductNameSuggestion> matches = const [];

  void selectImage(XFile? image) {
    if (_disposed) return;
    if (image?.path == _imagePath) return;
    _imagePath = image?.path;
    _image = image;
    final generation = ++_generation;
    analyzing = image != null;
    noProduct = false;
    errorMessage = null;
    detected = null;
    matches = const [];
    notifyListeners();
    if (image != null) _analyze(image, generation);
  }

  void retry() {
    if (analyzing || _image == null) return;
    final image = _image;
    _imagePath = null;
    selectImage(image);
  }

  Future<void> _analyze(XFile image, int generation) async {
    try {
      final result = await _vision.detectarProductoDesdeXFile(image);
      if (_disposed || generation != _generation) return;
      if (result.isNotEmpty) {
        await _products.loadCategories();
        if (_disposed || generation != _generation) return;
        try {
          matches = await _products.findRecognitionMatches(
            result.first.nombreEspanol,
          );
        } on Exception {
          matches = const [];
        }
        if (_disposed || generation != _generation) return;
      }
      detected = result.firstOrNull;
      noProduct = result.isEmpty;
    } on Exception catch (error) {
      if (_disposed || generation != _generation) return;
      errorMessage = error is AgroVisionException ? error.message : 'No se pudo analizar la foto. Puedes completar el formulario manualmente.';
    } finally {
      if (!_disposed && generation == _generation) {
        analyzing = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
