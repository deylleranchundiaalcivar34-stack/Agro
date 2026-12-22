import '../../../../core/widgets/agro_feedback.dart';
import 'package:flutter/material.dart';

import '../../../../core/router/navigation.dart';
import '../../../../core/constants/app_colors.dart';

import 'package:provider/provider.dart';

import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../profile/presentation/views/profile_orders_view.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/product_inventory.dart';
import '../../data/models/product_inventory_history.dart';
import '../../data/models/product_quantity.dart';
import '../../data/models/product_unit.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../viewmodels/product_inventory_viewmodel.dart';
import '../viewmodels/products_viewmodel.dart';
import '../widgets/product_scaffold.dart';
import '../widgets/external_inventory_dialog.dart';
import '../widgets/stock_balance_preview.dart';
import 'product_inventory_history_view.dart';

/// Vista de movimientos de stock libre para el productor propietario.
class ProductInventoryView extends StatefulWidget {
  const ProductInventoryView({
    super.key,
    required this.productName,
    required this.ownerId,
    required this.model,
    this.phaseName,
    this.historyBuilder,
    this.salesHistoryBuilder,
    this.ordersBuilder,
    this.onLegacyQuantity,
    this.embedded = false,
    this.enabled = inventoryEnabled,
  });

  final String productName;
  final String? phaseName;
  final String ownerId;
  final ProductInventoryViewModel model;
  final WidgetBuilder? historyBuilder;
  final WidgetBuilder? salesHistoryBuilder;
  final WidgetBuilder? ordersBuilder;
  final VoidCallback? onLegacyQuantity;
  final bool embedded;
  final bool enabled;

  /// Conserva el historial existente, también al entrar para corregir ventas.
  static WidgetBuilder historyForProduct(
    ProductsViewModel vm,
    AgriculturalProduct product, {
    ProductInventoryViewModel? inventory,
    InventoryHistoryFilter filter = InventoryHistoryFilter.all,
  }) =>
      (_) => ProductInventoryHistoryView(
        productName: product.name,
        phaseName: product.phaseName,
        ownerId: product.producerId,
        createModel: () => vm.inventoryHistoryFor(product.id),
        inventory: inventory,
        initialFilter: filter,
        enabled: true,
      );

  /// Abre el mismo inventario desde el detalle y el menú de Mis publicaciones.
  static Future<void> openForProduct(
    BuildContext context,
    AgriculturalProduct product,
  ) async {
    final auth = context.read<AuthViewModel>();
    if (!inventoryEnabled ||
        auth.currentUser?.id != product.producerId ||
        auth.selectedRole != UserRole.producer ||
        auth.isAdminProducerMode) {
      return;
    }
    final vm = context.read<ProductsViewModel>();
    final inventory = vm.inventoryFor(product);
    await Navigator.of(context, rootNavigator: true).push<void>(
      AgroPageRoute(
        builder: (_) => ProductInventoryView(
          productName: product.name,
          phaseName: product.phaseName,
          ownerId: product.producerId,
          model: inventory,
          historyBuilder: historyForProduct(vm, product, inventory: inventory),
          salesHistoryBuilder: historyForProduct(
            vm,
            product,
            inventory: inventory,
            filter: InventoryHistoryFilter.externalSales,
          ),
          ordersBuilder: (_) => ProfileOrdersView(productId: product.id),
        ),
      ),
    );
    if (context.mounted && inventory.changed) {
      await vm.refreshInventoryProducts();
    }
  }

  @override
  State<ProductInventoryView> createState() => _ProductInventoryViewState();
}

class _ProductInventoryViewState extends State<ProductInventoryView> {
  bool _confirming = false;

  bool _authorized(AuthViewModel auth) =>
      auth.currentUser?.id == widget.ownerId &&
      auth.selectedRole == UserRole.producer &&
      !auth.isAdminProducerMode;

  @override
  void initState() {
    super.initState();
    _scheduleRead();
  }

  @override
  void didUpdateWidget(covariant ProductInventoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model ||
        oldWidget.phaseName != widget.phaseName) {
      _scheduleRead();
    }
  }

  void _scheduleRead() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.enabled &&
          _authorized(context.read<AuthViewModel>())) {
        widget.model.load();
      }
    });
  }

  /// Conserva la confirmación y el envío como una sola interacción.
  Future<void> _confirm(InventoryAction action) async {
    if (_confirming || !widget.model.canMove) return;
    final stock = widget.model.stock!;
    setState(() => _confirming = true);
    try {
      final input = await showDialog<(double, String)>(
        context: context,
        builder: (_) => _MovementDialog(
          action: action,
          stock: stock,
          isAuthorized: _authorized,
        ),
      );
      if (input == null ||
          !mounted ||
          !_authorized(context.read<AuthViewModel>())) {
        return;
      }
      _showSuccess(await widget.model.submit(action, input.$1, input.$2));
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  void _open(WidgetBuilder builder) =>
      pushPageOnce<void>(context, AgroPageRoute(builder: builder));

  void _showSuccess(bool success) {
    if (!success || !mounted || !_authorized(context.read<AuthViewModel>())) {
      return;
    }
    ScaffoldMessenger.of(context).showAgroSnackBar(
      SnackBar(
        content: Text(switch (widget.model.confirmedAction) {
          InventoryAction.externalSale => 'Venta externa confirmada.',
          InventoryAction.externalCorrection => 'Corrección confirmada.',
          _ => 'Movimiento registrado.',
        }),
      ),
    );
  }

  // La confirmación persistida precede al envío y la pantalla siguiente relee V2.
  Future<void> _registerExternal() async {
    final model = widget.model;
    if (_confirming || !model.canSellExternally || !widget.enabled) return;
    final stock = model.stock!;
    setState(() => _confirming = true);
    try {
      final draft = await showDialog<ExternalInventoryDraft>(
        context: context,
        builder: (_) => ExternalInventoryDialog(
          productName: widget.productName,
          stock: stock,
          isAuthorized: _authorized,
        ),
      );
      if (draft == null ||
          !mounted ||
          !_authorized(context.read<AuthViewModel>())) {
        return;
      }
      await _showRecoveredExternal(
        await model.submit(
          InventoryAction.externalSale,
          draft.$1,
          draft.$2,
          external: draft.$3,
        ),
      );
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  Future<void> _showRecoveredExternal(bool success) async {
    _showSuccess(success);
    if (!success ||
        !mounted ||
        !_authorized(context.read<AuthViewModel>()) ||
        widget.model.confirmedAction?.isExternal != true ||
        widget.model.error != null) {
      return;
    }
    if (widget.historyBuilder case final builder?) {
      await pushPageOnce<void>(context, AgroPageRoute(builder: builder));
    }
  }

  // La operación recuperada se muestra completa y no admite edición.
  Widget _pending(PendingInventoryOperation operation, ProductUnit? unit) {
    final model = widget.model;
    final movement = operation.movement;
    final date = operation.createdAt.toLocal();
    final locale = MaterialLocalizations.of(context);
    final sign =
        movement.action == InventoryAction.loss ||
            movement.action == InventoryAction.externalSale ||
            movement.quantity < 0
        ? '−'
        : '+';
    final amount =
        '$sign${ProductQuantity.format(movement.quantity.abs())}'
        ' ${movement.external?.unit.symbol ?? unit?.symbol ?? ''}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              model.receiptConfirmed
                  ? 'Movimiento confirmado'
                  : 'Operación pendiente de verificación',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('${movement.action.label} · $amount'),
            Text(
              '${locale.formatCompactDate(date)} '
              '${locale.formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
            ),
            if (movement.reason.isNotEmpty) Text(movement.reason),
            if (movement.external case final details?) ...[
              if (details.channel case final channel?)
                Text('Canal: ${ExternalInventoryFields.channels[channel]}'),
              if (details.effectiveDate case final date?)
                Text('Fecha efectiva: $date'),
              if (details.channel != null)
                Text(
                  details.unitPrice == null
                      ? 'Precio no informado'
                      : 'Precio unitario: USD ${details.unitPrice}',
                ),
              if (details.originalId case final original?) ...[
                Text('Venta original: #$original'),
                const Text(
                  'Recuperación física confirmada al registrar el intento.',
                ),
              ],
            ],
            if (model.recoveryMessage case final message?) Text(message),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton(
                  onPressed: model.canRecover
                      ? () async => _showRecoveredExternal(await model.verify())
                      : null,
                  child: Text(
                    model.receiptConfirmed
                        ? 'Limpiar registro local'
                        : 'Verificar operación',
                  ),
                ),
                if (!model.receiptConfirmed)
                  FilledButton(
                    onPressed: model.canRetry
                        ? () async =>
                              _showRecoveredExternal(await model.retry())
                        : null,
                    child: const Text('Reintentar movimiento'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authorized = context.select<AuthViewModel, bool>(_authorized);
    final content = !widget.enabled || !authorized
        ? const Center(child: Text('Inventario no disponible.'))
        : ListenableBuilder(
            listenable: widget.model,
            builder: (context, _) => _inventoryContent(context),
          );
    if (widget.embedded) return AgroPanel(child: content);
    return ProductScaffold(
      appBar: const AgroPageAppBar(title: 'Inventario'),
      body: !widget.enabled || !authorized
          ? content
          : SingleChildScrollView(
              padding: const EdgeInsets.all(AgroUi.inset),
              child: content,
            ),
    );
  }

  /// El detalle y la ruta de Inventario comparten los saldos y sus operaciones.
  Widget _inventoryContent(BuildContext context) {
    final model = widget.model;
    final stock = model.stock;
    final unit = stock?.unit;
    final organic = stock?.organicQuantity;
    final reason = stock?.movements?.reason;
    // Mostrar solo funciones presentes en el cliente y evitar repetir el mismo rechazo.
    final notices = <String>{
      if (stock?.movements?.enabled == false)
        inventoryReasonMessage(reason) ??
            'Movimientos de stock no disponibles.',
      if (model.externalEnabled && stock?.externalSales?.enabled == false)
        inventoryReasonMessage(
              stock?.externalSales?.reason,
              externalSale: true,
            ) ??
            'Ventas fuera de Agro+ no disponibles.',
    };
    final hasBalance =
        stock?.incorporated == true &&
        reason != 'inventario_no_conciliado' &&
        reason != 'inventario_sin_apertura';
    final unknown = model.loading ? 'Consultando…' : 'No disponible';
    String amount(double? value) => value == null
        ? unknown
        : '${ProductQuantity.format(value)}${unit == null ? '' : ' ${unit.symbol}'}';
    final correction = model.externalActionsAvailable
        ? widget.salesHistoryBuilder
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.embedded ? 'Inventario' : widget.productName,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (!widget.embedded && widget.phaseName != null)
          Text(widget.phaseName!),
        const SizedBox(height: 8),
        if (model.loading || model.submitting)
          LinearProgressIndicator(
            semanticsLabel: model.loading
                ? 'Consultando inventario'
                : 'Procesando operación',
          ),
        if (organic != null)
          Text('No comercializable: ${amount(organic)}')
        else ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              borderRadius: AgroUi.corners,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Disponible: ${amount(hasBalance ? stock?.quantity : null)}',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(color: AppColors.primaryDark),
                ),
                const SizedBox(height: 8),
                Text(
                  'Reservado: ${amount(hasBalance ? stock?.reserved : null)}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (hasBalance && stock?.depleted == true) const Text('Agotado'),
          if (stock?.incorporated == false) ...[
            Text('Cantidad registrada: ${amount(stock?.quantity)}'),
            const Text('Producto pendiente de incorporación.'),
            if (widget.onLegacyQuantity != null)
              TextButton(
                onPressed:
                    model.loading || model.submitting || model.pending != null
                    ? null
                    : widget.onLegacyQuantity,
                child: const Text('Actualizar cantidad registrada'),
              ),
          ],
        ],
        if (model.error case final failure?) Text(failure),
        if (model.storageError case final failure?) Text(failure),
        if (model.externalAvailabilityError case final failure?) Text(failure),
        if (model.pendingOperation case final operation?)
          _pending(operation, unit),
        for (final notice in notices)
          if (notice != model.error) Text(notice),
        if (model.canSellExternally) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _confirming ? null : _registerExternal,
            icon: const Icon(Icons.point_of_sale_outlined),
            label: Text(InventoryAction.externalSale.label),
          ),
        ],
        if (model.canMove || correction != null)
          ExpansionTile(
            key: PageStorageKey('stock-movements:${model.productId}'),
            title: const Text('Movimientos de stock'),
            shape: const Border(),
            collapsedShape: const Border(),
            childrenPadding: const EdgeInsets.only(bottom: 8),
            tilePadding: EdgeInsets.zero,
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (model.canMove)
                for (final action in InventoryAction.manual)
                  OutlinedButton(
                    onPressed:
                        _confirming ||
                            (action == InventoryAction.loss &&
                                stock!.quantity == 0)
                        ? null
                        : () => _confirm(action),
                    child: Text(action.label),
                  ),
              if (correction != null)
                OutlinedButton(
                  onPressed: _confirming ? null : () => _open(correction),
                  child: const Text('Corregir una venta'),
                ),
            ],
          ),
        Wrap(
          spacing: 8,
          children: [
            if (widget.historyBuilder case final history?)
              TextButton.icon(
                onPressed: () => _open(history),
                icon: const Icon(Icons.history),
                label: const Text('Historial'),
              ),
            if (widget.ordersBuilder case final orders?)
              TextButton.icon(
                onPressed: () => _open(orders),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Pedidos asociados'),
              ),
            TextButton.icon(
              onPressed: model.loading || model.submitting || _confirming
                  ? null
                  : model.load,
              icon: const Icon(Icons.refresh),
              label: const Text('Actualizar saldo'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Solicita cantidad y motivo antes de confirmar un movimiento.
class _MovementDialog extends StatefulWidget {
  const _MovementDialog({
    required this.action,
    required this.stock,
    required this.isAuthorized,
  });
  final InventoryAction action;
  final ProductInventory stock;
  final bool Function(AuthViewModel) isAuthorized;

  @override
  State<_MovementDialog> createState() => _MovementDialogState();
}

class _MovementDialogState extends State<_MovementDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _reason = TextEditingController();
  bool _accepted = false;

  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!context.select<AuthViewModel, bool>(widget.isAuthorized)) {
      return AlertDialog(
        content: const Text('La sesión de inventario ya no está activa.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      );
    }
    final unit = widget.stock.unit!;
    final valid = widget.action.validateQuantity(_quantity.text, unit) == null;
    double parse(String raw) => double.parse(raw.trim().replaceAll(',', '.'));
    final quantity = valid ? parse(_quantity.text) : null;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.action.label),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Anticipa el efecto en el saldo antes del envío.
            Text(switch (widget.action) {
              InventoryAction.entry =>
                'La cantidad indicada se sumará al saldo disponible.',
              InventoryAction.adjustment => 'Registra la diferencia con el conteo físico. Usa un valor positivo para aumentar el saldo o negativo para reducirlo.',
              InventoryAction.loss =>
                'La cantidad indicada se retirará del saldo como pérdida.',
              _ => throw StateError(
                'El movimiento externo usa su propio formulario.',
              ),
            }),
            const SizedBox(height: 12),
            TextFormField(
              controller: _quantity,
              keyboardType: TextInputType.numberWithOptions(
                decimal: unit != ProductUnit.unidad,
                signed: widget.action == InventoryAction.adjustment,
              ),
              decoration: InputDecoration(
                labelText: 'Cantidad (${unit.symbol})',
                helperText: widget.action == InventoryAction.adjustment
                    ? 'Usa un signo menos para reducir el saldo.'
                    : null,
              ),
              onChanged: (_) => setState(() {}),
              validator: (value) =>
                  widget.action.validateQuantity(value, unit) ??
                  widget.stock.balanceError(widget.action, parse(value!)),
            ),
            TextFormField(
              controller: _reason,
              decoration: const InputDecoration(labelText: 'Motivo'),
              maxLength: 500,
              validator: InventoryMovement.validateReason,
            ),
            if (quantity != null)
              StockBalancePreview(
                stock: widget.stock,
                action: widget.action,
                quantity: quantity,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            if (_accepted || !_form.currentState!.validate()) return;
            _accepted = true;
            Navigator.of(context)
                .pop((parse(_quantity.text), _reason.text.trim()));
          },
          child: const Text('Confirmar movimiento'),
        ),
      ],
    );
  }
}
