/// Invalida snapshots de lectura tras escrituras confirmadas, sin cachear acuerdos.
class MarketplaceRevision {
  static int value = 0, references = 0;
  static void invalidateReferences() {
    references++;
    value++;
  }

  static void invalidate() => value++;
}
