import '../models/product_inventory.dart';
import 'inventory_pending_slot.dart';

InventoryPendingSlot inventoryPendingSlot(String account, String product) =>
    _UnsupportedSlot();

/// Mantiene disponibles las lecturas donde no hay almacenamiento nativo.
class _UnsupportedSlot implements InventoryPendingSlot {
  Never _unsupported() => throw UnsupportedError('Persistencia no disponible.');

  @override
  Future<PendingInventoryOperation?> read() async => _unsupported();

  @override
  Future<void> save(PendingInventoryOperation operation) async =>
      _unsupported();

  @override
  Future<void> remove(String key) async => _unsupported();
}
