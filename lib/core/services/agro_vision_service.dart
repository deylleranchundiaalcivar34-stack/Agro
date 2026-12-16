import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AgroVisionException implements Exception {
  const AgroVisionException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AgroVisionRawLabel {
  const AgroVisionRawLabel({required this.label, required this.confidence});
  final String label;
  final double confidence;
}

typedef AgroVisionDetector = Future<List<AgroVisionRawLabel>> Function(
  String imagePath,
);

class AgroProductoDetectado {
  const AgroProductoDetectado({
    required this.nombreEspanol,
    required this.etiquetaOriginal,
    required this.confianza,
    this.categoriaSugerida,
    this.descripcion,
  });
  final String nombreEspanol;
  final String etiquetaOriginal;
  final double confianza;
  final String? categoriaSugerida;
  final String? descripcion;
}

/// Sends the photo to a protected Supabase function that calls Gemini.
class AgroVisionService {
  AgroVisionService({
    AgroVisionDetector? detector,
    this.confidenceThreshold = 0.55,
  }) : _testDetector = detector;

  final AgroVisionDetector? _testDetector;
  final double confidenceThreshold;
  bool _disposed = false;

  bool get isSupported => !_disposed;

  Future<List<AgroProductoDetectado>> detectarProductoDesdeXFile(
    XFile image,
  ) async {
    if (_disposed) return const [];
    final detector = _testDetector;
    if (detector != null) {
      try {
        return _mapTestLabels(await detector(image.path));
      } catch (_) {
        return const [];
      }
    }
    return _consultarGemini(await image.readAsBytes());
  }

  Future<List<AgroProductoDetectado>> detectarProducto(String imagePath) async {
    final path = imagePath.trim();
    if (_disposed || path.isEmpty) return const [];
    final detector = _testDetector;
    if (detector != null) {
      try {
        return _mapTestLabels(await detector(path));
      } catch (_) {
        return const [];
      }
    }
    return _consultarGemini(await File(path).readAsBytes());
  }

  Future<List<AgroProductoDetectado>> _consultarGemini(Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw const AgroVisionException('Image is empty.');
    }
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const FormatException('No se pudo leer la imagen.');
    }
    final oriented = img.bakeOrientation(decoded);
    final resized = img.copyResize(
      oriented,
      width: oriented.width > 1024 ? 1024 : oriented.width,
      maintainAspect: true,
    );
    var jpeg = img.encodeJpg(resized, quality: 84);
    if (jpeg.length > 5 * 1024 * 1024) {
      jpeg = img.encodeJpg(resized, quality: 68);
    }
    if (jpeg.length > 5 * 1024 * 1024) {
      throw const FormatException('La foto es demasiado grande.');
    }
    if (Supabase.instance.client.auth.currentSession == null) {
      throw const AgroVisionException('Sign in to analyze this photo.');
    }
    final FunctionResponse response;
    try {
      response = await Supabase.instance.client.functions.invoke(
        'recognize-product',
        body: {'mimeType': 'image/jpeg', 'imageBase64': base64Encode(jpeg)},
      );
    } on FunctionException catch (error) {
      final details = error.details;
      final detail = details is Map
          ? [
              details['error']?.toString(),
              if (details['providerMessage'] != null)
                'Gemini: ${details['providerMessage']}',
              if (details['model'] != null) 'Model: ${details['model']}',
            ].whereType<String>().where((value) => value.isNotEmpty).join('\n')
          : null;
      final message = switch (error.status) {
        0 => 'No se pudo alcanzar Supabase. Revisa la conexion a internet.',
        401 => 'Supabase rechazo la sesion. Cierra sesion y vuelve a entrar.',
        404 => 'La funcion recognize-product no esta desplegada en Supabase.',
        413 => 'La foto supera el tamano permitido.',
        429 => 'Gemini alcanzo el limite de solicitudes. Intentalo mas tarde.',
        503 => detail ?? 'El servicio Gemini no esta configurado en Supabase.',
        504 => detail ?? 'Gemini tardo demasiado al analizar la imagen. Intentalo otra vez.',
        _ => detail ?? 'El servicio respondio con HTTP ${error.status}.',
      };
      throw AgroVisionException(message);
    }
    final data = response.data;
    if (data is! Map) {
      throw const AgroVisionException('Sign in to analyze this photo.');
    }
    if (data['isProduct'] != true) return const [];
    final name = data['productName']?.toString().trim() ?? '';
    if (name.isEmpty) return const [];
    final confidence =
        (data['confidence'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.0;
    if (confidence < confidenceThreshold) return const [];
    final category = data['category']?.toString().trim();
    final description = data['description']?.toString().trim();
    return [
      AgroProductoDetectado(
        nombreEspanol: name,
        etiquetaOriginal: name,
        confianza: confidence,
        categoriaSugerida: category == null || category.isEmpty
            ? null
            : category,
        descripcion: description == null || description.isEmpty
            ? null
            : description,
      ),
    ];
  }

  List<AgroProductoDetectado> _mapTestLabels(List<AgroVisionRawLabel> labels) {
    const catalog = <String, (String, String)>{
      'apple': ('Manzana', 'Frutas'),
      'banana': ('Banano', 'Frutas'),
      'plantain': ('Platano', 'Frutas'),
      'orange': ('Naranja', 'Frutas'),
      'lemon': ('Limon', 'Frutas'),
      'lime': ('Limon', 'Frutas'),
      'avocado': ('Aguacate', 'Frutas'),
      'tomato': ('Tomate', 'Hortalizas'),
      'potato': ('Papa', 'Tuberculos'),
      'carrot': ('Zanahoria', 'Hortalizas'),
      'onion': ('Cebolla', 'Hortalizas'),
      'bell pepper': ('Pimiento', 'Hortalizas'),
      'pepper': ('Pimiento', 'Hortalizas'),
      'corn': ('Maiz', 'Granos'),
      'maize': ('Maiz', 'Granos'),
      'coffee': ('Cafe', 'Granos'),
      'rice': ('Arroz', 'Granos'),
      'bean': ('Frejol', 'Legumbres'),
      'pea': ('Arveja', 'Legumbres'),
    };
    final best = <String, AgroProductoDetectado>{};
    for (final item in labels) {
      if (item.confidence < confidenceThreshold) continue;
      final entry = catalog[item.label.trim().toLowerCase()];
      if (entry == null) continue;
      final old = best[entry.$1];
      if (old == null || item.confidence > old.confianza) {
        best[entry.$1] = AgroProductoDetectado(
          nombreEspanol: entry.$1,
          etiquetaOriginal: item.label,
          confianza: item.confidence,
          categoriaSugerida: entry.$2,
        );
      }
    }
    return best.values.toList()
      ..sort((a, b) => b.confianza.compareTo(a.confianza));
  }

  Future<void> dispose() async => _disposed = true;
}
