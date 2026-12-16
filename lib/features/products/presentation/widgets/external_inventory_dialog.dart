import '../../../../core/widgets/agro_select_field.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../data/models/product_inventory.dart';
import '../../data/models/product_inventory_history.dart';
import '../../data/models/product_quantity.dart';
import 'stock_balance_preview.dart';

typedef ExternalInventoryDraft = (double, String, ExternalInventoryFields);

/// Confirma una venta o una devolución física antes de crear el intento persistente.
class ExternalInventoryDialog extends StatefulWidget {
  const ExternalInventoryDialog({
    super.key,
    required this.productName,
    required this.stock,
    this.original,
    this.correctedHundredths = 0,
    required this.isAuthorized,
  });

  final String productName;
  final ProductInventory stock;
  final InventoryHistoryItem? original;
  final int correctedHundredths;
  final bool Function(AuthViewModel) isAuthorized;

  @override
  State<ExternalInventoryDialog> createState() =>
      _ExternalInventoryDialogState();
}

class _ExternalInventoryDialogState extends State<ExternalInventoryDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _price = TextEditingController();
  final _note = TextEditingController();
  String? _channel;
  DateTime? _date;
  bool _recovered = false;
  bool _accepted = false;

  @override
  void dispose() {
    _quantity.dispose();
    _price.dispose();
    _note.dispose();
    super.dispose();
  }

  String get _priceText => _price.text.trim().replaceAll(',', '.');
  double? get _enteredQuantity =>
      double.tryParse(_quantity.text.trim().replaceAll(',', '.'));

  Future<void> _pickDate() async {
    final today = DateTime.parse(ExternalInventoryFields.businessDate);
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? today,
      firstDate: DateTime(1900),
      lastDate: today,
    );
    if (mounted && date != null) setState(() => _date = date);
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
    final original = widget.original;
    final correction = original != null;
    final action = correction
        ? InventoryAction.externalCorrection
        : InventoryAction.externalSale;
    final stock = widget.stock.quantity;
    final unit = widget.stock.unit!;
    final remaining = original == null
        ? 0.0
        : ((original.quantity * 100).round() - widget.correctedHundredths) /
              100;
    final quantity = _enteredQuantity;
    final validInput =
        quantity != null &&
        ProductQuantity.validate(_quantity.text, unit: unit) == null;
    final cents =
        !correction &&
            validInput &&
            _priceText.isNotEmpty &&
            ExternalInventoryFields.validatePrice(_priceText) == null
        ? ExternalInventoryFields.estimateCents(quantity, _priceText)
        : null;
    String amount(double value) =>
        '${ProductQuantity.format(value)} ${unit.symbol}';
    return AlertDialog(
      scrollable: true,
      title: Text(correction ? 'Corregir venta externa' : action.label),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.productName,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text('Stock libre: ${amount(stock)}'),
            if (original != null) ...[
              Text('Venta original: #${original.id}'),
              Text('Cantidad descontada: ${amount(original.quantity)}'),
              Text(
                'Ya restituido: ${amount(widget.correctedHundredths / 100)}',
              ),
              Text('Máximo por restituir: ${amount(remaining)}'),
            ],
            const SizedBox(height: 16),
            TextFormField(
              controller: _quantity,
              keyboardType: TextInputType.numberWithOptions(
                decimal: unit.value != 'unidad',
              ),
              decoration: InputDecoration(
                labelText:
                    '${correction ? 'Cantidad recuperada' : 'Cantidad vendida'} (${unit.symbol})',
              ),
              onChanged: (_) => setState(() {}),
              validator: (value) {
                final error = ProductQuantity.validate(value, unit: unit);
                if (error != null) return error;
                if (quantity! > (correction ? remaining : stock)) {
                  return correction
                      ? 'La cantidad supera lo pendiente de restituir.'
                      : 'La cantidad supera el stock libre.';
                }
                return widget.stock.balanceError(action, quantity);
              },
            ),
            if (!correction) ...[
              const SizedBox(height: 16),
              TextFormField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Precio unitario (USD, opcional)',
                ),
                onChanged: (_) => setState(() {}),
                validator: (value) =>
                    ExternalInventoryFields.validatePrice(value) ??
                    (cents != null && cents > 9999999999
                        ? 'El importe supera 99.999.999,99 USD.'
                        : null),
              ),
              if (_priceText.isEmpty)
                const Text('Importe estimado: no informado')
              else if (cents != null && cents <= 9999999999)
                Text(
                  'Importe estimado: USD ${cents ~/ 100},${(cents % 100).toString().padLeft(2, '0')}',
                ),
              const SizedBox(height: 16),
              AgroSelectField<String>(
                initialValue: _channel,
                decoration: const InputDecoration(labelText: 'Canal de venta'),
                options: [
                  for (final channel
                      in ExternalInventoryFields.channels.entries)
                    AgroSelectOption(channel.key, channel.value),
                ],
                onChanged: (value) => setState(() => _channel = value),
                validator: (value) =>
                    value == null ? 'Selecciona el canal.' : null,
              ),
              TextButton(
                onPressed: _pickDate,
                child: Text(
                  _date == null
                      ? 'Fecha efectiva (opcional)'
                      : 'Fecha efectiva: ${MaterialLocalizations.of(context).formatCompactDate(_date!)}',
                ),
              ),
              if (_date != null)
                TextButton(
                  onPressed: () => setState(() => _date = null),
                  child: const Text('Quitar fecha'),
                ),
            ],
            const SizedBox(height: 16),
            TextFormField(
              controller: _note,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: correction ? 'Motivo' : 'Observación (opcional)',
              ),
              maxLength: 500,
              validator: correction ? InventoryMovement.validateReason : null,
            ),
            if (validInput && (!correction || quantity <= remaining))
              StockBalancePreview(
                stock: widget.stock,
                action: action,
                quantity: quantity,
              ),
            if (correction)
              FormField<bool>(
                initialValue: false,
                validator: (value) =>
                    value == true ? null : 'Confirma la recuperación física.',
                builder: (field) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _recovered,
                      onChanged: (value) {
                        setState(() => _recovered = value ?? false);
                        field.didChange(_recovered);
                      },
                      title: const Text(
                        'Recuperé la cantidad en condiciones comercializables.',
                      ),
                    ),
                    if (field.errorText case final error?)
                      Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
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
            Navigator.of(context).pop((
              quantity!,
              _note.text.trim(),
              ExternalInventoryFields(
                unit: unit,
                channel: _channel,
                effectiveDate: _date == null
                    ? null
                    : ExternalInventoryFields.dateText(_date!),
                unitPrice: _priceText.isEmpty ? null : _priceText,
                originalId: original?.id,
                recovered: _recovered,
              ),
            ));
          },
          child: Text(correction ? 'Confirmar corrección' : 'Confirmar venta'),
        ),
      ],
    );
  }
}
