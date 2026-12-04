/// Fases permitidas al crear una publicaci?n.
enum ProductInitialPhase {
  preorder('Preventa'),
  directSale('Venta directa');

  const ProductInitialPhase(this.label);
  final String label;
}
