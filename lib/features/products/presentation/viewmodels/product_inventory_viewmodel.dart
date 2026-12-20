import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../data/models/product_inventory.dart';
import '../../data/services/inventory_pending_slot.dart';
import '../../data/services/product_inventory_service.dart';

/// Persiste primero y recupera el recibo sin repetir un movimiento confirmado.
class ProductInventoryViewModel extends ChangeNotifier {
  ProductInventoryViewModel({
    required this.productId,
    required this.read,
    required this.move,
    required this.receipt,
    required this.journal,
    required this.sessionActive,
    this.writesEnabled = true,
    this.externalEnabled = false,
    this.phaseName,
    this.checkHistoryV2,
    this.readCorrectedHundredths,
    String Function()? newKey,
  }) : _newKey = newKey ?? const Uuid().v4;

  final String productId;
  final Future<ProductInventory> Function(String) read;
  final Future<void> Function(String, InventoryMovement) move;
  final Future<InventoryReceipt> Function(String, InventoryMovement) receipt;
  final InventoryPendingSlot journal;
  final bool Function() sessionActive;
  final bool writesEnabled;
  final bool externalEnabled;
  String? phaseName;
  final Future<void> Function()? checkHistoryV2;
  final Future<int> Function(String, bool Function())? readCorrectedHundredths;
  final String Function() _newKey;

  ProductInventory? stock;
  PendingInventoryOperation? pendingOperation;
  InventoryMovement? get pending => pendingOperation?.movement;
  String? error;
  String? storageError;
  String? recoveryMessage;
  bool unavailable = false;
  bool loading = false;
  bool submitting = false;
  bool changed = false;
  bool _disposed = false;
  bool _journalReady = false;
  bool _receiptConfirmed = false;
  bool _historyV2Ready = false;
  InventoryAction? confirmedAction;
  String? externalAvailabilityError;

  bool get _active => !_disposed && sessionActive();
  bool get _movementReady =>
      _active &&
      writesEnabled &&
      (phaseName == null || _commercialPhase) &&
      _journalReady &&
      stock?.incorporated == true &&
      stock?.organicQuantity == null &&
      !loading &&
      !submitting &&
      pending == null;
  bool get canMove => _movementReady && stock?.movements?.enabled != false;
  bool get canRecover => _active && _journalReady && !loading && !submitting;
  bool get canRetry =>
      canRecover && pending != null && _resendAllowed(pending!);

  // La verificación del recibo permanece disponible durante una pausa.
  bool _resendAllowed(InventoryMovement movement) =>
      writesEnabled &&
      (movement.action.isExternal
          ? externalEnabled && stock?.externalSales?.enabled != false
          : stock?.movements?.enabled != false);
  bool get receiptConfirmed => _receiptConfirmed;
  bool get _commercialPhase => switch (phaseName?.trim().toLowerCase()) {
    'venta directa' || 'canales alternativos' => true,
    _ => false,
  };
  bool get externalActionsAvailable =>
      externalEnabled &&
      _historyV2Ready &&
      _commercialPhase &&
      _movementReady &&
      stock?.externalSales?.enabled != false;
  bool get canSellExternally =>
      externalActionsAvailable && (stock?.quantity ?? 0) > 0;

  Future<int> correctedHundredths(String originalId) async {
    final read = readCorrectedHundredths;
    if (!externalActionsAvailable || read == null) {
      throw const InventoryException('La corrección no está disponible.');
    }
    return read(originalId, () => _active && externalActionsAvailable);
  }

  Future<void> load() async {
    if (!_active || loading || submitting) return;
    loading = true;
    notifyListeners();
    try {
      // Una vista de solo lectura no depende del almacenamiento de escrituras.
      if (writesEnabled) await _loadPending();
      if (_active) {
        await _refresh();
        await _checkExternalHistory();
      }
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  // Abrir la pantalla solo lee el diario. Nunca envía ni repite la operación.
  Future<void> _loadPending() async {
    storageError = null;
    _journalReady = false;
    try {
      final saved = await journal.read();
      if (!_active) return;
      if (saved?.movement.key != pending?.key) _receiptConfirmed = false;
      pendingOperation = saved;
      _journalReady = true;
    } catch (_) {
      storageError = 'No se pudo leer el registro local. Los movimientos están bloqueados.';
    }
  }

  Future<bool> submit(
    InventoryAction action,
    double quantity,
    String reason, {
    ExternalInventoryFields? external,
  }) async {
    final unit = stock?.unit;
    if (unit == null || !(action.isExternal ? externalActionsAvailable : canMove)) {
      return false;
    }
    if (action.isExternal) {
      if (external?.unit != unit ||
          external?.validFor(action, quantity, reason.trim()) != true) {
        return false;
      }
    } else if (external != null ||
        action.validateQuantity(quantity.toString(), unit) != null ||
        InventoryMovement.validateReason(reason) != null) {
      return false;
    }
    if (stock!.balanceError(action, quantity) case final failure?) {
      error = failure;
      notifyListeners();
      return false;
    }

    final operation = PendingInventoryOperation(
      InventoryMovement(
        action: action,
        quantity: quantity,
        reason: reason.trim(),
        key: _newKey(),
        external: external,
      ),
      DateTime.now(),
    );
    _start();
    try {
      try {
        await journal.save(operation);
      } catch (_) {
        await _loadPending();
        storageError = 'No se pudo guardar la nueva operación. No se envió.';
        return false;
      }
      if (!_active) return false;
      pendingOperation = operation;
      return await _send(operation.movement, fresh: true);
    } finally {
      _stop();
    }
  }

  Future<bool> verify() => _recover(resend: false);
  Future<bool> retry() => _recover(resend: true);

  // Incluso Reintentar consulta primero el recibo para no repetir una confirmación.
  Future<bool> _recover({required bool resend}) async {
    final movement = pending;
    if (!canRecover || movement == null) return false;
    _start();
    try {
      final status = _receiptConfirmed
          ? InventoryReceipt.confirmed
          : await receipt(productId, movement);
      if (!_active) return false;
      switch (status) {
        case InventoryReceipt.confirmed:
          return await _finish(movement);
        case InventoryReceipt.conflict:
          recoveryMessage = 'La clave está asociada a otro movimiento. Se conservó el registro.';
          return false;
        case InventoryReceipt.absent:
          final canResend = _resendAllowed(movement);
          if (resend && canResend) return await _send(movement, fresh: false);
          recoveryMessage = canResend
              ? 'Todavía no hay recibo. Puedes reintentar con los mismos datos.'
              : 'Todavía no hay recibo. El reintento está pausado y el registro se conservó.';
          return false;
      }
    } catch (_) {
      recoveryMessage =
          'No se pudo verificar la operación. Se conservó el registro.';
      return false;
    } finally {
      _stop();
    }
  }

  Future<bool> _send(InventoryMovement movement, {required bool fresh}) async {
    try {
      await move(productId, movement);
    } on InventoryException catch (failure) {
      if (fresh && failure.rejected) await _remove(movement);
      if (failure.unavailable) {
        unavailable = true;
        stock = null;
      } else if (_active && failure.reason != null) {
        // Relee el saldo y los controles si el servidor rechazó un dato obsoleto.
        await _refresh();
      }
      error = failure.message;
      if (pending != null) {
        recoveryMessage = 'La operación sigue pendiente de verificación.';
      }
      return false;
    } catch (_) {
      recoveryMessage = 'No se recibió la confirmación. Verifica o reintenta la misma operación.';
      return false;
    }
    return _finish(movement);
  }

  Future<bool> _finish(InventoryMovement movement) async {
    _receiptConfirmed = true;
    changed = true;
    confirmedAction = movement.action;
    await _remove(movement);
    if (_active) await _refresh();
    return true;
  }

  Future<void> _remove(InventoryMovement movement) async {
    try {
      await journal.remove(movement.key);
      pendingOperation = null;
      _receiptConfirmed = false;
    } catch (_) {
      storageError = _receiptConfirmed
          ? 'El movimiento está confirmado. Falta limpiar su registro local.'
          : 'No se pudo limpiar el registro local.';
    }
  }

  void _start() {
    submitting = true;
    error = null;
    storageError = null;
    recoveryMessage = null;
    notifyListeners();
  }

  void _stop() {
    submitting = false;
    if (!_disposed) notifyListeners();
  }

  // El saldo tiene su propio resultado y no puede deshacer una confirmación.
  Future<void> _refresh() async {
    error = null;
    unavailable = false;
    try {
      final current = await read(productId);
      if (_active) stock = current;
    } on InventoryException catch (failure) {
      stock = null;
      unavailable = failure.unavailable;
      error = failure.message;
    } catch (_) {
      stock = null;
      error = 'No se pudo consultar el inventario. Intenta de nuevo.';
    }
  }

  // La disponibilidad de V2 se comprueba antes de ofrecer escrituras externas.
  Future<void> _checkExternalHistory() async {
    _historyV2Ready = false;
    externalAvailabilityError = null;
    final check = checkHistoryV2;
    if (!_active ||
        !externalEnabled ||
        !_commercialPhase ||
        stock?.incorporated != true ||
        stock?.externalSales?.enabled == false ||
        check == null) {
      return;
    }
    try {
      await check();
      if (_active) _historyV2Ready = true;
    } on InventoryException catch (failure) {
      if (_active) externalAvailabilityError = failure.message;
    } catch (_) {
      if (_active) {
        externalAvailabilityError =
            'No se pudo verificar el historial V2 para las ventas externas.';
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
