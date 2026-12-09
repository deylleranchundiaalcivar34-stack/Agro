/// Presenta los decimales significativos del importe, con un mínimo de dos.
String formatPurchaseAmount(String value) {
  final parts = value.split('.');
  final fraction = parts.length == 2
      ? parts.last.replaceFirst(RegExp(r'0+$'), '')
      : '';
  return '${parts.first}.${fraction.padRight(2, '0')}';
}
