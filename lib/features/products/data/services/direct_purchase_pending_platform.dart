import '../models/direct_purchase.dart';
import 'direct_purchase_slot.dart';

DirectPurchaseSlot directPurchaseSlot(String account, String product) =>
    _UnsupportedDirectPurchaseSlot();

/// Bloquea el envío donde no se puede garantizar un diario persistente.
class _UnsupportedDirectPurchaseSlot implements DirectPurchaseSlot {
  Never _unsupported() =>
      throw UnsupportedError('Persistencia comercial no disponible.');

  @override
  Future<DirectPurchaseAttempt?> read() async => _unsupported();

  @override
  Future<void> save(DirectPurchaseAttempt attempt) async => _unsupported();

  @override
  Future<void> remove(String key) async => _unsupported();
}
