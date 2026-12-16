import 'package:proyecto_agro/features/products/data/models/product_inventory.dart';
import 'package:proyecto_agro/features/products/data/services/inventory_pending_slot.dart';

/// Diario inyectable para aislar pruebas de la interfaz y fallos de disco.
class MemoryInventoryJournal implements InventoryPendingSlot {
  PendingInventoryOperation? current;
  bool failSave = false;
  bool failRemove = false;

  @override
  Future<PendingInventoryOperation?> read() async => current;

  @override
  Future<void> save(PendingInventoryOperation operation) async {
    if (failSave || current != null) throw StateError('Diario no disponible');
    current = operation;
  }

  @override
  Future<void> remove(String key) async {
    if (failRemove || current?.movement.key != key) {
      throw StateError('No se pudo limpiar el diario');
    }
    current = null;
  }
}
