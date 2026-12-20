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
  bool offline = false;
  bool rejected = false;
  bool get hasPhoto => _image != null;
  bool get photoValidated =>
      detected?.serverValidated == true &&
      matches.isNotEmpty &&
      !analyzing &&
      !rejected;
  Future<bool> hasConnection() => _vision.hasConnection();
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
    offline = false;
    rejected = false;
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
      List<ProductNameSuggestion> catalogueMatches = const [];
      if (result.isNotEmpty) {
        await _products.loadCategories();
        if (_disposed || generation != _generation) return;
        try {
          catalogueMatches = await _products.findRecognitionMatches(
            result.first.nombreEspanol,
          );
        } on Exception {
          catalogueMatches = const [];
        }
        if (_disposed || generation != _generation) return;
      }
      matches = result.firstOrNull?.serverValidated == true
          ? catalogueMatches
                .where(
                  (match) =>
                      ProductNameSuggestion.normalizeQuery(match.name) ==
                      ProductNameSuggestion.normalizeQuery(
                        result.first.nombreEspanol,
                      ),
                )
                .toList()
          : catalogueMatches;
      detected = result.firstOrNull;
      // Sin catálogo disponible no se puede concluir que la fotografía sea ajena.
      if (result.isNotEmpty && matches.isEmpty) {
        errorMessage = 'No se pudo validar el producto con el catálogo. La foto sigue pendiente.';
      }
      noProduct = result.isEmpty;
    } on Exception catch (error) {
      if (_disposed || generation != _generation) return;
      offline = error is AgroVisionException && error.offline;
      rejected = error is AgroVisionException && error.rejected;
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
