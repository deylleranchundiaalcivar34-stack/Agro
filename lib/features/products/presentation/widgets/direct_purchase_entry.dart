import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../chat/data/models/unified_chat.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/direct_purchase.dart';
import '../viewmodels/products_viewmodel.dart';
import '../views/direct_purchase_view.dart' show isDirectPurchaseAccount;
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
    return _AccountPurchaseEntry(
      key: ValueKey((account, productId)),
      account: account,
      productId: productId,
      product: product,
      canonicalEnabled: comp01Enabled,
    );
  }
}

class _AccountPurchaseEntry extends StatefulWidget {
  const _AccountPurchaseEntry({
    super.key,
    required this.account,
    required this.productId,
    required this.canonicalEnabled,
    this.product,
  });

  final String account;
  final String productId;
  final AgriculturalProduct? product;
  final bool canonicalEnabled;

  @override
  State<_AccountPurchaseEntry> createState() => _AccountPurchaseEntryState();
}

class _AccountPurchaseEntryState extends State<_AccountPurchaseEntry> {
  late final _pending = context
      .read<ProductsViewModel>()
      .hasPendingDirectPurchase(widget.account, widget.productId);

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _pending,
    builder: (context, state) {
      if (state.connectionState != ConnectionState.done) {
        return const SizedBox.shrink();
      }
      final legacyClear = state.data == false && !state.hasError;
      // El diario legado queda intacto y separado de COMP-01.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (state.data == true)
            const Text(
              'Hay una solicitud anterior guardada. La recuperación queda pendiente.',
            ),
          if (state.hasError)
            const Text(
              'No se pudo revisar si hay una solicitud anterior guardada.',
            ),
          if (widget.canonicalEnabled)
            CanonicalPurchaseEntry(
              account: widget.account,
              productId: widget.productId,
              product: widget.product,
              allowNew: legacyClear,
            ),
        ],
      );
    },
  );
}
