import '../models/product_inventory.dart';

/// Una sola operación inmutable pendiente por cuenta y producto.
abstract interface class InventoryPendingSlot {
  Future<PendingInventoryOperation?> read();
  Future<void> save(PendingInventoryOperation operation);
  Future<void> remove(String key);
}
