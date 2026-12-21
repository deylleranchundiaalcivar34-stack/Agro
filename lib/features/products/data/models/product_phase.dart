/// Nombres de las fases existentes; no agrega roles ni permisos de lectura.
enum ProductPhase {
  presale('Preventa'),
  directSale('Venta directa'),
  alternativeChannels('Canales alternativos'),
  organic('Aprovechamiento orgánico');

  const ProductPhase(this.label);
  final String label;

  bool matches(String name) => name.trim().toLowerCase() == label.toLowerCase();
}
