/// Entrega variantes limitadas de Cloudinary sin alterar la fotografia original.
class AgroImageSource {
  const AgroImageSource._();

  static int pixels(double logicalWidth, double devicePixelRatio) =>
      (logicalWidth * devicePixelRatio).ceil().clamp(1, 2048);

  static String thumbnail(String url, int requestedPixels) =>
      _variant(url, requestedPixels, detail: false);

  static String detail(String url, int requestedPixels) =>
      _variant(url, requestedPixels, detail: true);

  static String _variant(
    String url,
    int requestedPixels, {
    required bool detail,
  }) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'res.cloudinary.com' ||
        uri.pathSegments.length < 4 ||
        uri.pathSegments[1] != 'image' ||
        uri.pathSegments[2] != 'upload' ||
        uri.pathSegments[3].startsWith('s--')) {
      return url;
    }
    // Un conjunto pequeno de variantes comparte entradas de disco y memoria.
    const sizes = [128, 256, 512, 1024, 1600, 2048];
    final target = requestedPixels.clamp(1, detail ? 2048 : 1024);
    final width = sizes.firstWhere((size) => size >= target);
    final marker = '/image/upload/';
    final at = url.indexOf(marker);
    if (at < 0) return url;
    final options = detail
        ? 'f_auto,q_auto:best,c_limit,w_$width'
        : 'f_auto,q_auto,c_limit,w_$width';
    return '${url.substring(0, at + marker.length)}$options/${url.substring(at + marker.length)}';
  }
}
