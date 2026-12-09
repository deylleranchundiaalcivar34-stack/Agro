import '../models/direct_purchase.dart';

/// Un intento por cuenta y producto, con la conversación original dentro del registro.
abstract interface class DirectPurchaseSlot {
  Future<DirectPurchaseAttempt?> read();
  Future<void> save(DirectPurchaseAttempt attempt);
  Future<void> remove(String key);
}
