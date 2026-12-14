import '../../../../core/router/navigation.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../chat/data/models/unified_chat.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/direct_purchase.dart';
import '../viewmodels/products_viewmodel.dart';
import '../views/direct_purchase_view.dart';
import 'canonical_purchase_entry.dart';

/// Entrada del detalle para compra al precio público o recuperación del intento anterior.
class DirectPurchaseEntry extends StatelessWidget {
  const DirectPurchaseEntry({
    super.key,
    required this.productId,
    this.product,
    this.enabled = commercialNegotiationEnabled,
  });

  final String productId;
  final AgriculturalProduct? product;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if ((!enabled && !comp01Enabled) || kIsWeb) return const SizedBox.shrink();
    final account = context.select<AuthViewModel, String?>((auth) {
      final id = auth.currentUser?.id;
      return id != null && isDirectPurchaseAccount(auth, id) ? id : null;
    });
    if (account == null || product?.producerId == account) {
      return const SizedBox.shrink();
    }
    if (comp01Enabled) {
      return CanonicalPurchaseEntry(
        key: ValueKey((account, productId)),
        account: account,
        productId: productId,
        product: product,
      );
    }
    return _AccountPurchaseEntry(
      key: ValueKey((account, productId)),
      account: account,
      productId: productId,
      product: product,
    );
  }
}

class _AccountPurchaseEntry extends StatefulWidget {
  const _AccountPurchaseEntry({
    super.key,
    required this.account,
    required this.productId,
    this.product,
  });

  final String account;
  final String productId;
  final AgriculturalProduct? product;

  @override
  State<_AccountPurchaseEntry> createState() => _AccountPurchaseEntryState();
}

class _AccountPurchaseEntryState extends State<_AccountPurchaseEntry> {
  Future<bool>? _pending;
  bool _opening = false;

  // Si el detalle perdió visibilidad, la única acción posible es recuperar un intento guardado.
  Future<void> _open({bool negotiated = false}) async {
    if (_opening) return;
    final auth = context.read<AuthViewModel>();
    final account = widget.account;
    bool allowed() => isDirectPurchaseAccount(auth, account);
    if (!allowed()) return;
    setState(() => _opening = true);
    final model = context.read<ProductsViewModel>().directPurchaseFor(
      widget.account,
      widget.productId,
      eligibleSession: allowed,
      product: widget.product,
      negotiated: negotiated,
    );
    try {
      await Navigator.of(context).push<void>(
        AgroPageRoute(builder: (_) => DirectPurchaseView(model: model)),
      );
    } finally {
      if (mounted) {
        setState(() {
          _opening = false;
          _pending = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    if (product != null && canNegotiateProduct(product, widget.account)) {
      return Wrap(
        spacing: 8,
        children: [
          if (canRequestDirectPurchase(product, widget.account))
            OutlinedButton(
              onPressed: _opening ? null : _open,
              child: const Text('Solicitar compra'),
            ),
          OutlinedButton(
            onPressed: _opening ? null : () => _open(negotiated: true),
            child: const Text('Negociar precio'),
          ),
        ],
      );
    }
    _pending ??= context.read<ProductsViewModel>().hasPendingDirectPurchase(
      widget.account,
      widget.productId,
    );
    return FutureBuilder<bool>(
      future: _pending,
      builder: (context, state) => state.data == true
          ? OutlinedButton(
              onPressed: _opening ? null : _open,
              child: const Text('Recuperar solicitud de compra'),
            )
          : const SizedBox.shrink(),
    );
  }
}
