import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/direct_purchase.dart';
import 'direct_purchase_slot.dart';
import 'private_pending_file.dart';

DirectPurchaseSlot directPurchaseSlot(String account, String product) =>
    NativeDirectPurchaseSlot(account, product, getApplicationSupportDirectory);

/// Usa el mismo almacenamiento excluido de copias, con un ámbito comercial separado.
class NativeDirectPurchaseSlot implements DirectPurchaseSlot {
  NativeDirectPurchaseSlot(
    this.account,
    this.product,
    Future<Directory> Function() directory,
  ) : _file = PrivatePendingFile(directory, 'compra_directa/$account/$product');

  final String account;
  final String product;
  final PrivatePendingFile _file;

  Future<DirectPurchaseAttempt?> _read(File file) async {
    if (!await file.exists()) return null;
    final attempt = DirectPurchaseAttempt.fromMap(
      jsonDecode(await file.readAsString()) as Map<String, dynamic>,
    );
    _checkScope(attempt);
    return attempt;
  }

  void _checkScope(DirectPurchaseAttempt attempt) {
    if (attempt.account != account || attempt.productId != product) {
      throw const FormatException('Ámbito comercial inválido.');
    }
  }

  @override
  Future<DirectPurchaseAttempt?> read() => _file.locked(_read);

  @override
  Future<void> save(DirectPurchaseAttempt attempt) => _file.locked((file) {
    _checkScope(attempt);
    return PrivatePendingFile.writeNew(file, attempt.toMap());
  });

  @override
  Future<void> remove(String key) => _file.locked((file) async {
    final attempt = await _read(file);
    if (attempt?.key != key) throw StateError('La operación comercial cambió.');
    await file.delete();
  });
}
