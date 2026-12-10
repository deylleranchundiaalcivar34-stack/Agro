import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../data/models/product_inventory.dart';
import '../../data/models/product_quantity.dart';
import '../../data/models/product_unit.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../viewmodels/product_inventory_viewmodel.dart';
import '../widgets/product_scaffold.dart';
import '../widgets/external_inventory_dialog.dart';

/// Vista de movimientos de stock libre para el productor propietario.
class ProductInventoryView extends StatefulWidget {
  const ProductInventoryView({
    super.key,
    required this.productName,
    required this.ownerId,
    required this.model,
    this.phaseName,
    this.historyBuilder,
    this.enabled = inventoryEnabled,
  });

  final String productName;
  final String? phaseName;
  final String ownerId;
  final ProductInventoryViewModel model;
  final WidgetBuilder? historyBuilder;
  final bool enabled;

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
    if (widget.enabled && _authorized(context.read<AuthViewModel>())) {
      widget.model.load();
    }
  }

  /// Conserva la confirmación y el envío como una sola interacción.
  Future<void> _confirm(InventoryAction action, ProductUnit unit) async {
    if (_confirming || !widget.model.canMove) return;
    setState(() => _confirming = true);
    try {
      final input = await showDialog<(double, String)>(
        context: context,
        builder: (_) => _MovementDialog(action: action, unit: unit),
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

  void _showSuccess(bool success) {
    if (!success || !mounted || !_authorized(context.read<AuthViewModel>())) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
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
      await Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: builder));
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
                    onPressed: model.canRecover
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
    return ProductScaffold(
      appBar: const AgroPageAppBar(title: 'Inventario'),
      body: !widget.enabled || !authorized
          ? const Center(child: Text('Inventario no disponible.'))
          : ListenableBuilder(
              listenable: widget.model,
              builder: (context, _) {
                final model = widget.model;
                final stock = model.stock;
                final unit = stock?.unit;
                return ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    Text(
                      widget.productName,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (widget.phaseName case final phase?) Text(phase),
                    // Historial también explica el estado de un producto legado.
                    if (widget.historyBuilder case final historyBuilder?)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(builder: historyBuilder),
                        ),
                        icon: const Icon(Icons.history),
                        label: const Text('Historial'),
                      ),
                    const SizedBox(height: 16),
                    if (model.loading || model.submitting)
                      LinearProgressIndicator(
                        semanticsLabel: model.loading
                            ? 'Consultando inventario'
                            : 'Procesando operación',
                      ),
                    if (stock != null) ...[
                      Text(
                        'Cantidad disponible: ${ProductQuantity.format(stock.quantity)}'
                        '${unit == null ? '' : ' ${unit.symbol}'}',
                      ),
                      if (!stock.incorporated)
                        const Text('Producto pendiente de incorporación.'),
                      if (stock.depleted) const Text('Agotado'),
                      if (stock.incorporated && stock.quantity > 0)
                        const Text('Producto disponible'),
                      if (stock.organicQuantity case final quantity?)
                        Text(
                          'Destinado a aprovechamiento orgánico: '
                          '${ProductQuantity.format(quantity)}'
                          '${unit == null ? '' : ' ${unit.symbol}'}',
                        ),
                    ],
                    if (model.error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(model.error!),
                      ),
                    if (model.storageError case final failure?) Text(failure),
                    if (model.externalAvailabilityError case final failure?)
                      Text(failure),
                    if (model.pendingOperation case final operation?)
                      _pending(operation, unit),
                    TextButton.icon(
                      onPressed: model.loading || model.submitting
                          ? null
                          : model.load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Actualizar saldo'),
                    ),
                    if (stock?.incorporated == true &&
                        stock?.organicQuantity == null &&
                        unit != null &&
                        model.pending == null) ...[
                      const SizedBox(height: 16),
                      for (final action in InventoryAction.manual)
                        OutlinedButton(
                          onPressed: model.canMove && !_confirming
                              ? () => _confirm(action, unit)
                              : null,
                          child: Text(action.label),
                        ),
                    ],
                    if (model.canSellExternally)
                      OutlinedButton(
                        onPressed: _confirming ? null : _registerExternal,
                        child: const Text('Registrar venta externa'),
                      ),
                  ],
                );
              },
            ),
    );
  }
}

/// Solicita cantidad y motivo antes de confirmar un movimiento.
class _MovementDialog extends StatefulWidget {
  const _MovementDialog({required this.action, required this.unit});
  final InventoryAction action;
  final ProductUnit unit;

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
  Widget build(BuildContext context) => AlertDialog(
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
            InventoryAction.adjustment => 'Un ajuste positivo aumenta el saldo. Un ajuste negativo lo reduce.',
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
              decimal: widget.unit != ProductUnit.unidad,
              signed: widget.action == InventoryAction.adjustment,
            ),
            decoration: InputDecoration(
              labelText: 'Cantidad (${widget.unit.symbol})',
              helperText: widget.action == InventoryAction.adjustment
                  ? 'Usa un signo menos para reducir el saldo.'
                  : null,
            ),
            validator: (value) =>
                widget.action.validateQuantity(value, widget.unit),
          ),
          TextFormField(
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Motivo'),
            maxLength: 500,
            validator: InventoryMovement.validateReason,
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
          final quantity = double.parse(
            _quantity.text.trim().replaceAll(',', '.'),
          );
          _accepted = true;
          Navigator.of(context).pop((quantity, _reason.text.trim()));
        },
        child: const Text('Confirmar movimiento'),
      ),
    ],
  );
}
