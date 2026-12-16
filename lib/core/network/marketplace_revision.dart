import 'package:flutter/foundation.dart';

/// Invalida snapshots de lectura tras escrituras confirmadas, sin cachear acuerdos.
class MarketplaceRevision {
  static final _changes = ValueNotifier<int>(0);
  static ValueListenable<int> get changes => _changes;
  static int get value => _changes.value;
  static int references = 0;
  static void invalidateReferences() {
    references++;
    invalidate();
  }

  static void invalidate() => _changes.value++;
}
