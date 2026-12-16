import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/marketplace_revision.dart';
import '../../../../core/network/supabase_service.dart';
import '../models/product_inventory.dart';
import '../models/product_inventory_history.dart';

/// Error presentado sin exponer la respuesta interna del proveedor.
class InventoryException implements Exception {
  const InventoryException(
    this.message, {
    this.unavailable = false,
    this.rejected = false,
    this.reason,
  });
  final String message;
  final bool unavailable;
  final bool rejected;
  final String? reason;
}

typedef InventoryRpc = Future<dynamic> Function(
  String name,
  Map<String, dynamic> params,
);

/// Traduce los contratos RPC y distingue rechazos confirmados de fallos inciertos.
class ProductInventoryService {
  ProductInventoryService(SupabaseService service)
    : _rpc = ((name, params) async => service.client.rpc(name, params: params));

  ProductInventoryService.withRpc(this._rpc);
  final InventoryRpc _rpc;
  static const _historyRpc = 'agro_listar_movimientos_inventario_v2';
  static const _legacyHistoryRpc = 'agro_listar_movimientos_inventario';

  // V2 conserva el historial completo. Los filtros de calendario se envían en UTC.
  Future<InventoryHistoryPage> history(
    String productId,
    InventoryHistoryFilter filter,
    DateTime? from,
    DateTime? until,
    String? cursor,
  ) async {
    // V1 admite los mismos parámetros de inventario básico, pero carece de filtros externos.
    final supportsV1 =
        filter != InventoryHistoryFilter.externalSales &&
        filter != InventoryHistoryFilter.externalCorrections;
    final row = await _call(_historyRpc, {
      'p_producto': productId,
      if (filter.types.isNotEmpty)
        'p_tipos': filter.types.map((type) => type.code).toList(),
      if (from != null) 'p_desde': from.toUtc().toIso8601String(),
      if (until != null) 'p_hasta': until.toUtc().toIso8601String(),
      'p_antes_de': ?cursor,
    }, historyFallback: supportsV1);
    return InventoryHistoryPage.fromMap(row);
  }

  Future<ProductInventory> read(String productId) async {
    final row = await _call('agro_consultar_inventario', {
      'p_producto': productId,
    });
    final stock = ProductInventory.fromMap(row);
    if (stock.productId != productId) {
      throw const FormatException('El inventario corresponde a otro producto.');
    }
    return stock;
  }

  // La verificación compara el recibo con los argumentos originales.
  Future<InventoryReceipt> verify(
    String productId,
    InventoryMovement movement,
  ) async {
    final external = movement.external;
    final row = external != null
        ? await _call('agro_verificar_venta_externa', {
            'p_producto': productId,
            'p_clave': movement.key,
            'p_solicitud': {
              'tipo': movement.action.ledgerType(movement.quantity),
              'cantidad': movement.quantity,
              'unidad': external.originalId == null
                  ? external.unit.value
                  : null,
              'fecha_efectiva': external.effectiveDate,
              'precio_unitario': double.tryParse(external.unitPrice ?? ''),
              'importe_declarado': null,
              'canal': external.channel,
              'observacion':
                  external.originalId == null && movement.reason.isNotEmpty
                  ? movement.reason
                  : null,
              'id_original': external.originalId,
              'motivo': external.originalId == null
                  ? 'Venta externa'
                  : movement.reason,
              'recuperado': external.originalId == null
                  ? null
                  : external.recovered,
            },
          })
        : await _call('agro_verificar_movimiento_inventario', {
            'p_producto': productId,
            'p_clave': movement.key,
            'p_tipo': movement.action.ledgerType(movement.quantity),
            'p_cantidad': movement.quantity.abs(),
            'p_motivo': movement.reason,
          });
    if (row['estado'] == 'confirmado') MarketplaceRevision.invalidate();
    return switch (row['estado']) {
      'ausente' => InventoryReceipt.absent,
      'confirmado' => InventoryReceipt.confirmed,
      'conflicto' => InventoryReceipt.conflict,
      _ => throw const FormatException('Respuesta de recibo inválida.'),
    };
  }

  Future<void> move(String productId, InventoryMovement movement) async {
    if (movement.action.isExternal) {
      await _moveExternal(productId, movement);
      MarketplaceRevision.invalidate();
      return;
    }
    final rpc = switch (movement.action) {
      InventoryAction.entry => 'agro_registrar_entrada_inventario',
      InventoryAction.adjustment => 'agro_ajustar_inventario_libre',
      InventoryAction.loss => 'agro_registrar_perdida_inventario',
      _ => throw StateError('Operación de inventario inválida.'),
    };
    final quantityKey = movement.action == InventoryAction.adjustment
        ? 'p_delta'
        : 'p_cantidad';
    final row = await _call(rpc, {
      'p_producto': productId,
      quantityKey: movement.quantity,
      'p_motivo': movement.reason,
      'p_clave': movement.key,
    });
    if (row['id_producto'] != productId ||
        row['clave_operacion'] != movement.key ||
        row['id_movimiento'] is! num) {
      throw const FormatException('No se pudo verificar el movimiento.');
    }
    MarketplaceRevision.invalidate();
  }

  // Los IDs bigint y el precio se envían como texto exacto a los argumentos tipados.
  Future<void> _moveExternal(
    String productId,
    InventoryMovement movement,
  ) async {
    final details = movement.external!;
    final correction = movement.action == InventoryAction.externalCorrection;
    final row = await _call(
      correction
          ? 'agro_corregir_venta_externa'
          : 'agro_registrar_venta_externa',
      {
        'p_producto': productId,
        'p_cantidad': movement.quantity,
        'p_clave': movement.key,
        if (correction) ...{
          'p_original': details.originalId,
          'p_motivo': movement.reason,
          'p_stock_recuperado': details.recovered,
        } else ...{
          'p_unidad': details.unit.value,
          'p_canal': details.channel,
          'p_fecha_efectiva': ?details.effectiveDate,
          'p_precio_unitario': ?details.unitPrice,
          if (movement.reason.isNotEmpty) 'p_observacion': movement.reason,
        },
      },
    );
    final item = InventoryHistoryItem.fromMap(row);
    if (item.typeCode != movement.action.ledgerType(movement.quantity) ||
        item.quantity != movement.quantity ||
        item.unit != details.unit ||
        item.external?.originalId != details.originalId) {
      throw const FormatException(
        'No se pudo confirmar el movimiento externo.',
      );
    }
  }

  // El contrato no trae un acumulado por venta. Se recorren todas las correcciones autorizadas.
  Future<int> correctedHundredths(
    String productId,
    String originalId,
    bool Function() active,
  ) async {
    var corrected = 0;
    String? cursor;
    do {
      if (!active()) throw StateError('La sesión de inventario cambió.');
      final page = await history(
        productId,
        InventoryHistoryFilter.externalCorrections,
        null,
        null,
        cursor,
      );
      if (!active()) throw StateError('La sesión de inventario cambió.');
      for (final item in page.items) {
        if (item.type != InventoryMovementType.externalCorrection ||
            item.external?.originalId == null) {
          throw const FormatException('Corrección de inventario inválida.');
        }
        if (item.external!.originalId == originalId) {
          corrected += (item.quantity * 100).round();
        }
      }
      final next = page.cursor;
      if (next != null &&
          cursor != null &&
          BigInt.parse(next) >= BigInt.parse(cursor)) {
        throw const FormatException('Cursor de correcciones inválido.');
      }
      cursor = next;
    } while (cursor != null);
    return corrected;
  }

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> params, {
    bool historyFallback = false,
  }) async {
    try {
      final row = await _rpc(name, params);
      if (row is! Map<String, dynamic>) {
        throw const FormatException('Respuesta de inventario inválida.');
      }
      return row;
    } on PostgrestException catch (error) {
      final reason = error.details;
      // Si el control cambió después de la lectura, identificar la operación rechazada.
      final externalSale = name.contains('venta_externa');
      final reasonMessage = inventoryReasonMessage(
        reason,
        externalSale: externalSale,
      );
      if (reason is String && reasonMessage != null) {
        throw InventoryException(
          reasonMessage,
          reason: reason,
          rejected: error.code != '23505',
        );
      }
      if (externalSale) {
        final message = switch (error.code) {
          'PGRST202' || '42883' => 'Las operaciones de venta externa aún no están disponibles en el servidor.',
          '23514' =>
            name == 'agro_corregir_venta_externa'
                ? 'La cantidad supera el límite de corrección o cambió la fase comercial.'
                : 'No hay stock libre suficiente o la fase ya no admite ventas externas.',
          _ => null,
        };
        if (message != null) {
          throw InventoryException(message, rejected: true);
        }
      }
      if (name == _historyRpc || name == _legacyHistoryRpc) {
        // Una dependencia SQL ausente dentro de V2 también puede producir 42883.
        if (name == _historyRpc &&
            historyFallback &&
            error.code == 'PGRST202' &&
            error.message.contains('public.$_historyRpc(')) {
          return _call(_legacyHistoryRpc, params);
        }
        final message = switch (error.code) {
          'PGRST202' ||
          '42883' => 'El historial aún no está disponible en este servidor.',
          '0A000' => 'Actualiza Agro+ para consultar el historial completo.',
          '42501' || 'PGRST301' || 'PGRST303' =>
            'No tienes permiso para consultar este historial. '
                'Verifica que tu sesión sea la del productor titular.',
          '22023' => 'Revisa los filtros del historial de inventario.',
          _ => null,
        };
        if (message != null) throw InventoryException(message);
      }
      final message = switch (error.code) {
        'PGRST202' || '42883' => 'Inventario no disponible en este entorno.',
        '42501' => 'No tienes permiso para operar este inventario.',
        '22023' => 'Revisa la cantidad, unidad y motivo.',
        '23514' => 'La operación no es compatible con el saldo disponible.',
        '23505' => 'La clave ya corresponde a otro movimiento.',
        '55000' => 'El inventario requiere incorporación o conciliación.',
        _ => null,
      };
      if (message == null) rethrow;
      throw InventoryException(
        message,
        unavailable: error.code == 'PGRST202' || error.code == '42883',
        rejected: error.code != '23505',
      );
    } on http.ClientException {
      if (name != _historyRpc &&
          name != _legacyHistoryRpc &&
          name != 'agro_consultar_inventario') {
        rethrow;
      }
      throw const InventoryException(
        'No se pudo conectar. Revisa tu conexión e intenta de nuevo.',
      );
    } on TimeoutException {
      if (name != _historyRpc &&
          name != _legacyHistoryRpc &&
          name != 'agro_consultar_inventario') {
        rethrow;
      }
      throw const InventoryException(
        'La consulta tardó demasiado. Revisa tu conexión e intenta de nuevo.',
      );
    }
  }
}
