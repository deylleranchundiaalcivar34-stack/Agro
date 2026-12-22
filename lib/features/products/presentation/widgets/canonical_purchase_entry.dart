import '../../../../core/widgets/agro_feedback.dart';
import '../../../../core/router/navigation.dart';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/constants/app_routes.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../chat/data/repositories/canonical_purchases_repository.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/direct_purchase.dart';
import 'canonical_purchase_dialog.dart';

/// Entrada de compra y recuperación separada del contacto y del flujo legado.
class CanonicalPurchaseEntry extends StatefulWidget {
  const CanonicalPurchaseEntry({
    super.key,
    required this.account,
    required this.productId,
    this.product,
    this.allowNew = true,
  });
  final String account;
  final String productId;
  final AgriculturalProduct? product;
  final bool allowNew;

  @override
  State<CanonicalPurchaseEntry> createState() => _CanonicalPurchaseEntryState();
}

class _CanonicalPurchaseEntryState extends State<CanonicalPurchaseEntry> {
  final _repository = CanonicalPurchasesRepository(SupabaseService());
  late Future<Map<String, dynamic>?> _pending = _readPending();
  bool _busy = false;

  Future<Map<String, dynamic>?> _readPending() =>
      _repository.pending(widget.account, widget.productId);

  Future<void> _open(bool recover) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final product = widget.product;
      String? quantity;
      String? price;
      if (!recover) {
        if (!widget.allowNew ||
            product == null ||
            !product.isDirectSale ||
            !canRequestDirectPurchase(product, widget.account)) {
          return;
        }
        price = product.unitPrice.toStringAsFixed(4);
        quantity = await _confirmQuantity(product, price);
        if (!mounted || quantity == null) return;
      }
      final room = await _repository.submit(
        widget.account,
        widget.productId,
        quantity: quantity,
        seenPrice: price,
        unit: product?.unit?.value,
      );
      if (mounted) context.pushOnce('${AppRoutes.chatList}/$room');
    } catch (error) {
      if (!mounted) return;
      final code = error is PostgrestException ? error.code : null;
      final message = switch (code) {
        'P0001' =>
          'El precio cambió. Actualiza la ficha y revisa el precio publicado.',
        '23514' ||
        '22023' => 'Revisa la cantidad y la disponibilidad del producto.',
        '42501' => 'Esta cuenta no puede solicitar la compra del producto.',
        _ => 'No se pudo confirmar la compra. Puedes verificar el intento guardado.',
      };
      ScaffoldMessenger.of(context)
          .showAgroSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pending = _readPending();
        });
      }
    }
  }

  Future<String?> _confirmQuantity(AgriculturalProduct product, String price) =>
      showDialog<String>(
        context: context,
        builder: (_) => CanonicalPurchaseDialog(product: product, price: price),
      );

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>?>(
    future: _pending,
    builder: (context, snapshot) {
      final saved = snapshot.data;
      if (saved != null) {
        return OutlinedButton(
          onPressed: _busy ? null : () => _open(true),
          child: const Text('Verificar o reintentar compra guardada'),
        );
      }
      final product = widget.product;
      if (snapshot.connectionState != ConnectionState.done ||
          snapshot.hasError ||
          !widget.allowNew ||
          product == null ||
          !product.isDirectSale ||
          !canRequestDirectPurchase(product, widget.account)) {
        return const SizedBox.shrink();
      }
      return FilledButton(
        onPressed: _busy ? null : () => _open(false),
        child: const Text('Solicitar compra'),
      );
    },
  );
}
