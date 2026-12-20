import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'dart:convert';

import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AgroVisionException implements Exception {
  const AgroVisionException(
    this.message, {
    this.offline = false,
    this.rejected = false,
  });
  final bool offline;
  final bool rejected;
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
    this.serverValidated = false,
  });
  final String nombreEspanol;
  final String etiquetaOriginal;
  final double confianza;
  final String? categoriaSugerida;
  final String? descripcion;
  final bool serverValidated;
}

/// Sends the photo to a protected Supabase function that calls Gemini.
class AgroVisionService {
  static const maxImageBytes = 4 * 1024 * 1024;

  AgroVisionService({
    AgroVisionDetector? detector,
    this.confidenceThreshold = 0.55,
  }) : _testDetector = detector;

  final AgroVisionDetector? _testDetector;
  final double confidenceThreshold;
  bool _disposed = false;
  final _cache =
      <
        ({
          String owner,
          DateTime at,
          Uint8List bytes,
          List<AgroProductoDetectado> result,
        })
      >[];

  Future<bool> hasConnection() async {
    try {
      final origin = Uri.parse(Supabase.instance.client.rest.url);
      await http
          .get(origin.replace(path: '/auth/v1/health', query: ''))
          .timeout(const Duration(seconds: 5));
      return true;
    } catch (_) {
      return false;
    }
  }

  bool get isSupported => !_disposed;

  Future<String> generateDescription({
    required String name,
    required int categoryId,
  }) async {
    final client = Supabase.instance.client;
    final owner = client.auth.currentUser?.id;
    if (_disposed || owner == null || !await hasConnection()) {
      throw const AgroVisionException(
        'Sin conexión. Puedes escribir u omitir la descripción.',
      );
    }
    try {
      if (_disposed || client.auth.currentUser?.id != owner) {
        throw StateError('La sesión cambió.');
      }
      final response = await client.functions
          .invoke(
            'recognize-product',
            body: {
              'mode': 'description',
              'productName': name,
              'categoryId': categoryId,
            },
          )
          .timeout(const Duration(seconds: 40));
      if (_disposed || client.auth.currentUser?.id != owner) {
        throw StateError('La sesión cambió.');
      }
      final text = response.data is Map ? response.data['description'] : null;
      if (response.status != 200 ||
          text is! String ||
          text.trim().isEmpty ||
          text.runes.length > 500) {
        throw const FormatException('Descripción inválida.');
      }
      return text.trim();
    } catch (_) {
      throw const AgroVisionException(
        'No se pudo generar la descripción. Puedes escribirla u omitirla.',
      );
    }
  }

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

  Future<List<AgroProductoDetectado>> _consultarGemini(Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw const AgroVisionException('La foto está vacía. Elige otra imagen.');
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
    if (jpeg.length > maxImageBytes) {
      jpeg = img.encodeJpg(resized, quality: 68);
    }
    if (jpeg.length > maxImageBytes) {
      throw const FormatException('La foto es demasiado grande.');
    }
    if (Supabase.instance.client.auth.currentSession == null) {
      throw const AgroVisionException('Inicia sesión para analizar la foto.');
    }
    final owner = Supabase.instance.client.auth.currentUser!.id;
    _cache.removeWhere(
      (entry) =>
          entry.owner != owner ||
          DateTime.now().difference(entry.at) > const Duration(minutes: 10),
    );
    for (final entry in _cache) {
      if (listEquals(entry.bytes, jpeg)) return entry.result;
    }
    if (!await hasConnection()) {
      throw const AgroVisionException(
        'Sin conexión. La foto está pendiente de validar; tus datos se conservan.',
        offline: true,
      );
    }
    final FunctionResponse response;
    try {
      response = await Supabase.instance.client.functions.invoke(
        'recognize-product',
        body: {'mimeType': 'image/jpeg', 'imageBase64': base64Encode(jpeg)},
      );
    } on FunctionException catch (error) {
      final message = switch (error.status) {
        401 || 403 =>
          'Tu sesión expiró. Vuelve a iniciar sesión para analizar la foto.',
        413 => 'La foto es demasiado grande. Elige otra imagen más pequeña.',
        429 =>
          'Se alcanzó un límite temporal de análisis. Inténtalo más tarde.',
        502 => 'No pudimos reconocer el producto. Prueba otra foto o inténtalo de nuevo.',
        503 => 'El reconocimiento no está disponible por ahora. Puedes completar los datos manualmente.',
        504 => 'El análisis tardó demasiado. Revisa tu conexión e inténtalo de nuevo.',
        _ => 'No se pudo analizar la foto. Revisa tu conexión o completa los datos manualmente.',
      };
      throw AgroVisionException(message, offline: error.status == 0);
    } on http.ClientException {
      throw const AgroVisionException(
        'Se perdió la conexión. Reintenta cuando tengas internet.',
        offline: true,
      );
    } on TimeoutException {
      throw const AgroVisionException(
        'No se pudo conectar. La foto sigue pendiente de validar.',
        offline: true,
      );
    }
    final data = response.data;
    if (data is! Map) {
      throw const AgroVisionException(
        'La respuesta del reconocimiento no es valida.',
      );
    }
    if (data['isProduct'] != true) {
      throw AgroVisionException(
        data['validationStatus'] == 'rejected'
            ? 'La foto no corresponde a un producto admitido. Cámbiala o elimínala para continuar.'
            : 'Foto no validada: puede ser borrosa, ambigua o contener varios productos. Usa una foto clara de un solo producto.',
        rejected:
            data['validationStatus'] == 'rejected' ||
            data['validationStatus'] == null,
      );
    }
    final name = data['productName']?.toString().trim() ?? '';
    if (name.isEmpty) return const [];
    final rawConfidence = data['confidence'];
    final confidence = rawConfidence is num && rawConfidence.isFinite
        ? rawConfidence.toDouble().clamp(0.0, 1.0)
        : 0.0;
    if (confidence < confidenceThreshold) return const [];
    final category = data['category']?.toString().trim();
    final description = data['description']?.toString().trim();
    final result = [
      AgroProductoDetectado(
        serverValidated:
            data['validationVersion'] == 2 &&
            data['validationStatus'] == 'accepted',
        nombreEspanol: name,
        etiquetaOriginal: name,
        confianza: confidence,
        categoriaSugerida: category == null || category.isEmpty
            ? null
            : category,
        descripcion:
            data['validationVersion'] != 2 ||
                description == null ||
                description.isEmpty
            ? null
            : description,
      ),
    ];
    if (data['validationVersion'] == 2) {
      _cache.add((
        owner: owner,
        at: DateTime.now(),
        bytes: Uint8List.fromList(jpeg),
        result: result,
      ));
      if (_cache.length > 3) _cache.removeAt(0);
    }
    return result;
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
