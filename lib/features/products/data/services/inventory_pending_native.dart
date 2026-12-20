import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/product_inventory.dart';
import '../models/product_unit.dart';
import 'inventory_pending_slot.dart';
import 'private_pending_file.dart';

InventoryPendingSlot inventoryPendingSlot(String account, String product) =>
    NativeInventoryPendingSlot(
      account: account,
      product: product,
      directory: getApplicationSupportDirectory,
    );

/// Diario local en el directorio privado de la app. El archivo visible solo
/// aparece tras completar y vaciar la escritura temporal.
class NativeInventoryPendingSlot implements InventoryPendingSlot {
  NativeInventoryPendingSlot({
    required this.account,
    required this.product,
    required this.directory,
  });

  final String account;
  final String product;
  final Future<Directory> Function() directory;
  PrivatePendingFile get _file =>
      PrivatePendingFile(directory, '$account/$product');

  Future<PendingInventoryOperation?> _read(File file) async {
    if (!await file.exists()) return null;
    final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    if (data['cuenta'] != account || data['producto'] != product) {
      throw const FormatException('Ámbito de inventario inválido.');
    }
    final action = InventoryAction.values.byName(data['tipo'] as String);
    final quantity = (data['cantidad'] as num).toDouble();
    final reason = data['motivo'] as String;
    final key = data['clave'] as String;
    final external = data['venta_externa'] == null
        ? null
        : ExternalInventoryFields.fromMap(
            data['venta_externa'] as Map<String, dynamic>,
          );
    final valid = action.isExternal
        ? external?.validFor(action, quantity, reason) == true
        : external == null &&
              action.validateQuantity(quantity.toString(), ProductUnit.kg) ==
                  null &&
              InventoryMovement.validateReason(reason) == null;
    if (!RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$')
            .hasMatch(key) ||
        !quantity.isFinite ||
        !valid ||
        reason != reason.trim()) {
      throw const FormatException('Operación pendiente inválida.');
    }
    return PendingInventoryOperation(
      InventoryMovement(
        action: action,
        quantity: quantity,
        reason: reason,
        key: key,
        external: external,
      ),
      DateTime.parse(data['fecha'] as String),
    );
  }

  @override
  Future<PendingInventoryOperation?> read() => _file.locked(_read);

  @override
  Future<void> save(PendingInventoryOperation operation) =>
      _file.locked((file) async {
        final movement = operation.movement;
        await PrivatePendingFile.writeNew(file, {
          'cuenta': account,
          'producto': product,
          'tipo': movement.action.name,
          'cantidad': movement.quantity,
          'motivo': movement.reason,
          'clave': movement.key,
          'fecha': operation.createdAt.toUtc().toIso8601String(),
          if (movement.external case final details?)
            'venta_externa': details.toMap(),
        });
      });

  @override
  Future<void> remove(String key) => _file.locked((file) async {
    final saved = await _read(file);
    if (saved == null) return;
    if (saved.movement.key != key) {
      throw StateError('La operación pendiente cambió.');
    }
    await file.delete();
  });
}
