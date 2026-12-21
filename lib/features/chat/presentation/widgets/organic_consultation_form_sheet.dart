import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../products/data/models/organic_offer.dart';
import '../../../products/data/models/product_quantity.dart';
import '../../../products/presentation/widgets/product_card.dart'
    show imagenProducto;
import '../../data/models/contact_request.dart';
import '../../data/repositories/contact_requests_repository.dart';

/// Formulario de consulta orgánica (`agro_consultar_oferta_organica`) sin precio ni negociación.
class OrganicConsultationFormSheet extends StatefulWidget {
  const OrganicConsultationFormSheet({
    super.key,
    required this.offer,
    required this.repository,
    this.account,
    this.closeOnDuplicate = false,
  });

  final OrganicOffer offer;
  final ContactRequestsRepository repository;
  final String? account;
  final bool closeOnDuplicate;

  @override
  State<OrganicConsultationFormSheet> createState() =>
      _OrganicConsultationFormSheetState();
}

class _OrganicConsultationFormSheetState
    extends State<OrganicConsultationFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _quantityController = TextEditingController();
  final _messageController = TextEditingController();
  bool _messageEdited = false;
  bool _sending = false;
  String? _errorMessage;

  @override
  void dispose() {
    _quantityController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  String? get _unitLabel {
    final unit = widget.offer.unit?.symbol ?? widget.offer.rawUnit?.trim();
    return unit == null || unit.isEmpty ? null : unit;
  }

  void _updateSuggestedMessage(String value) {
    if (_messageEdited) return;
    final quantity = double.tryParse(value.trim().replaceAll(',', '.'));
    if (quantity == null ||
        !quantity.isFinite ||
        quantity <= 0 ||
        ProductQuantity.validate(value, unit: widget.offer.unit) != null) {
      _messageController.clear();
      return;
    }
    _messageController.text = ContactRequest.buildOrganicInitialMessage(
      productName: widget.offer.name,
      quantity: quantity,
      unit: _unitLabel,
    );
    _messageController.selection = TextSelection.collapsed(
      offset: _messageController.text.length,
    );
  }

  String? _validateQuantity(String? value) {
    if (widget.offer.quantity <= 0) {
      return 'Esta oferta ya no tiene disponibilidad orgánica.';
    }
    final baseError = ProductQuantity.validate(value, unit: widget.offer.unit);
    if (baseError != null) return baseError;
    final parsed = ProductQuantity.parse(value!);
    if (parsed > widget.offer.quantity) {
      return 'La cantidad solicitada supera la disponibilidad actual (${widget.offer.quantityWithUnit}).';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_sending) return;
    if (!_formKey.currentState!.validate()) return;
    final quantity = ProductQuantity.parse(_quantityController.text);
    setState(() {
      _sending = true;
      _errorMessage = null;
    });
    try {
      // Mantiene el aislamiento de sesión si la cuenta cambió mientras la hoja estaba abierta.
      if (widget.account != null &&
          widget.account != widget.repository.currentUserId) {
        if (mounted) Navigator.pop(context);
        return;
      }
      final request = await widget.repository.createOrganicWithRetry(
        productId: widget.offer.productId,
        quantity: quantity,
        initialMessage: _messageController.text,
      );
      if (mounted) Navigator.pop(context, request);
    } on OrganicOfferException catch (error) {
      if (!mounted) return;
      if (widget.closeOnDuplicate && error.isDuplicateCycle) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        _sending = false;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _errorMessage =
            'No se pudo enviar la consulta orgánica. Puedes reintentar sin duplicar la solicitud.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final zone = widget.offer.displayZone;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Consultar oferta orgánica',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Acuerda el aprovechamiento del lote directamente por chat, sin precios ni reservas automáticas.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primarySurface.withValues(alpha: .55),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: .2),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 64,
                            height: 64,
                            child: imagenProducto(
                              widget.offer.photoUrl,
                              height: 64,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primarySurface,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'Aprovechamiento orgánico',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: AppColors.primaryDark,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                widget.offer.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Disponible: ${widget.offer.quantityWithUnit}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (zone != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  'Zona aproximada: $zone',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const Key('organic-consult-quantity'),
                    controller: _quantityController,
                    enabled: !_sending,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: _updateSuggestedMessage,
                    decoration: InputDecoration(
                      labelText: 'Cantidad solicitada',
                      hintText:
                          'Máximo ${widget.offer.formattedQuantity}',
                      suffixText: _unitLabel,
                      border: const OutlineInputBorder(),
                    ),
                    validator: _validateQuantity,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('organic-consult-message'),
                    controller: _messageController,
                    enabled: !_sending,
                    minLines: 3,
                    maxLines: 5,
                    maxLength: 2000,
                    onChanged: (_) => _messageEdited = true,
                    buildCounter:
                        (
                          context, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => Text(
                          '$currentLength/${maxLength ?? 2000} caracteres',
                          style: theme.textTheme.bodySmall,
                        ),
                    decoration: const InputDecoration(
                      labelText: 'Mensaje inicial',
                      hintText:
                          'Indica cómo te gustaría coordinar el retiro o aprovechamiento.',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final trimmed = (value ?? '').trim();
                      if (trimmed.isEmpty) {
                        return 'Escribe un mensaje para enviar la consulta orgánica.';
                      }
                      if (trimmed.length > 2000) {
                        return 'El mensaje no puede superar 2000 caracteres.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'La consulta no reserva saldo ni genera pedidos, pagos ni movimientos en el inventario comercial.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.error.withValues(alpha: .3),
                        ),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _sending
                              ? null
                              : () => Navigator.pop(context),
                          child: const Text('Cancelar'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          key: const Key('organic-consult-submit'),
                          onPressed: _sending ? null : _submit,
                          icon: _sending
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.send_rounded),
                          label: Text(
                            _sending ? 'Enviando...' : 'Enviar consulta',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
