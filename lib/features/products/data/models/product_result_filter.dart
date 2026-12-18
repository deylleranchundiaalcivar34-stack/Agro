abstract final class ProductResultFilter {
  static bool validId(String value) =>
      RegExp(r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$')
          .hasMatch(value);
  static bool valid(List<String> ids) =>
      ids.isNotEmpty && ids.length <= 8 && ids.every(validId);
  // Un parámetro inválido produce cero resultados; nunca amplía al catálogo entero.
  static List<String>? parse(String? value) {
    if (value == null) return null;
    if (value.length > 295) return const [];
    final ids = value.split(',');
    return valid(ids) ? ids.toSet().toList(growable: false) : const [];
  }
}
