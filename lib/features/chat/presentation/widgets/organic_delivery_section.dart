import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/product_quantity.dart';
import '../../../products/data/models/product_unit.dart';
import '../../data/models/consultation_context.dart';
import '../../data/models/contact_request.dart';
import '../../data/models/organic_delivery.dart';
import '../../data/repositories/organic_deliveries_repository.dart';
import '../../utils/chat_timestamp_formatter.dart';

/// Sección de entregas de aprovechamiento orgánico dentro de una consulta orgánica aceptada.
/// Nunca renderiza precios, pedidos, reservas ni negociación comercial.
class OrganicDeliverySection extends StatefulWidget {
  const OrganicDeliverySection({
    super.key,
    required this.request,
    required this.conversationId,
    required this.account,
    required this.readOnly,
    this.organicContext,
    this.organicContextLoading = false,
    this.supabaseService,
    this.repository,
    this.storage,
    this.changes,
    this.enabledOverride,
    this.onDeliveryChanged,
  });

  final ContactRequest request;
  final String conversationId;
  final String account;
  final bool readOnly;
  final ConsultationContext? organicContext;
  final bool organicContextLoading;
  final SupabaseService? supabaseService;
  final OrganicDeliveriesRepository? repository;
  final SharedPreferencesAsync? storage;
  final Stream<void>? changes;
  final bool? enabledOverride;
  final VoidCallback? onDeliveryChanged;

  @override
  State<OrganicDeliverySection> createState() => _OrganicDeliverySectionState();
}

class _OrganicDeliverySectionState extends State<OrganicDeliverySection> {
  late final OrganicDeliveriesRepository _repository =
      widget.repository ??
      OrganicDeliveriesRepository(
        widget.supabaseService ?? SupabaseService(),
        storage: widget.storage,
        enabledOverride: widget.enabledOverride,
      );

  final _quantityController = TextEditingController();
  final _observationController = TextEditingController();
  StreamSubscription<List<OrganicDelivery>>? _subscription;
  List<OrganicDelivery> _deliveries = const [];
  final _busyDeliveries = <String>{};
  ({String key, Map<String, Object?> args})? _pendingRetry;
  bool _loading = true;
  bool _registering = false;
  bool _showForm = false;
  String? _error;
  String? _notice;

  bool get _enabled => _repository.isEnabled;
  bool get _isProducer => widget.account == widget.request.recipientId;
  bool get _isReceptor => widget.account == widget.request.buyerId;
  bool get _canWrite => !widget.readOnly && (_isProducer || _isReceptor);
  bool get _canRegister =>
      _canWrite &&
      _isProducer &&
      widget.request.isAccepted &&
      widget.organicContext?.allowsOrganicDelivery == true;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant OrganicDeliverySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request.id != widget.request.id ||
        oldWidget.account != widget.account ||
        oldWidget.changes != widget.changes) {
      unawaited(_subscription?.cancel());
      _start();
    }
  }

  String get _conversationId {
    final direct = widget.conversationId.trim();
    if (direct.isNotEmpty) return direct;
    final fromCtx = widget.organicContext?.conversationId.trim() ?? '';
    if (fromCtx.isNotEmpty) return fromCtx;
    return widget.request.chatId?.trim() ?? '';
  }

  void _start() {
    final convId = _conversationId;
    if (!_enabled ||
        !widget.request.isOrganic ||
        !widget.request.isAccepted ||
        convId.isEmpty) {
      _loading = false;
      return;
    }
    _loading = true;
    _error = null;
    unawaited(_loadPendingRetry());
    _subscription = _repository
        .watch(
          widget.account,
          convId,
          requestId: widget.request.id,
          changes: widget.changes,
        )
        .listen(
          (deliveries) {
            if (!mounted) return;
            setState(() {
              _deliveries = deliveries;
              _loading = false;
              _error = null;
            });
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _error = error.toString();
            });
          },
        );
  }

  Future<void> _loadPendingRetry() async {
    try {
      final pending = await _repository.pendingOperation(
        widget.account,
        'reg.${widget.request.id}',
      );
      if (mounted) {
        setState(() => _pendingRetry = pending);
      }
    } catch (_) {
      // Diario corrupto ignorado sin bloquear la vista.
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _quantityController.dispose();
    _observationController.dispose();
    super.dispose();
  }

  ProductUnit? get _unit =>
      widget.organicContext?.unit ??
      ProductUnit.fromValue(widget.request.productUnit);

  String get _unitLabel {
    final raw =
        widget.organicContext?.rawUnit ?? widget.request.productUnit ?? '';
    return _unit?.symbol ?? raw.trim();
  }

  Future<void> _refreshAll() async {
    final convId = _conversationId;
    if (convId.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _repository.list(
        widget.account,
        conversationId: convId,
        requestId: widget.request.id,
      );
      if (mounted) {
        setState(() {
          _deliveries = list;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.toString();
        });
      }
    }
  }

  double? _parseAndValidateQuantity(String raw) {
    final normalized = raw.trim().replaceAll(',', '.');
    final value = double.tryParse(normalized);
    if (value == null || !value.isFinite || value <= 0) {
      setState(() => _error = 'Ingresa una cantidad mayor a cero.');
      return null;
    }
    if ((value * 100).roundToDouble() != value * 100 &&
        (value - double.parse(value.toStringAsFixed(2))).abs() > 1e-9) {
      setState(
        () => _error = 'La cantidad admite como máximo dos decimales.',
      );
      return null;
    }
    if (_unit == ProductUnit.unidad && value != value.truncateToDouble()) {
      setState(
        () => _error = 'Para unidades debes ingresar una cantidad entera.',
      );
      return null;
    }
    final maxAvailable = widget.organicContext?.availableOrganic;
    if (maxAvailable != null && value > maxAvailable + 1e-9) {
      setState(
        () => _error =
            'La cantidad supera la disponibilidad orgánica actual '
            '(${ProductQuantity.format(maxAvailable)} $_unitLabel).',
      );
      return null;
    }
    return double.parse(value.toStringAsFixed(2));
  }

  Future<void> _submitRegister({
    required double quantity,
    String? observation,
  }) async {
    if (_registering) return;
    setState(() {
      _registering = true;
      _error = null;
      _notice = null;
    });
    try {
      final created = await _repository.register(
        requestId: widget.request.id,
        quantity: quantity,
        observation: observation,
      );
      if (!mounted) return;
      _quantityController.clear();
      _observationController.clear();
      setState(() {
        _registering = false;
        _showForm = false;
        _pendingRetry = null;
        _notice = created.availableOrganicAfter == 0
            ? 'Entrega registrada. El lote quedó sin disponibilidad y se ocultó del listado público hasta una nueva oferta manual.'
            : 'Entrega registrada y apartada (${created.formattedQuantity}).';
      });
      unawaited(_refreshAll());
      widget.onDeliveryChanged?.call();
    } catch (error) {
      await _loadPendingRetry();
      if (!mounted) return;
      setState(() {
        _registering = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _retryRegister() async {
    final pending = _pendingRetry;
    if (pending == null || _registering) return;
    final rawQty = pending.args['quantity'];
    final qty = rawQty is num ? rawQty.toDouble() : null;
    if (qty == null) {
      await _repository.clearPending(widget.account, 'reg.${widget.request.id}');
      if (mounted) setState(() => _pendingRetry = null);
      return;
    }
    await _submitRegister(
      quantity: qty,
      observation: pending.args['observation']?.toString(),
    );
  }

  Future<void> _confirmDelivery(OrganicDelivery delivery) async {
    if (_busyDeliveries.contains(delivery.id)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Confirmar recepción orgánica'),
        content: Text(
          'Confirmarás que recibiste ${delivery.formattedQuantity} de ${delivery.productName}. '
          'Esta acción no se puede revertir ni vuelve a descontar saldo del lote.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Confirmar recepción'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busyDeliveries.add(delivery.id);
      _error = null;
      _notice = null;
    });
    try {
      await _repository.confirm(
        deliveryId: delivery.id,
        revision: delivery.revision,
      );
      if (!mounted) return;
      setState(() {
        _busyDeliveries.remove(delivery.id);
        _notice = 'Recepción orgánica confirmada.';
      });
      unawaited(_refreshAll());
      widget.onDeliveryChanged?.call();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busyDeliveries.remove(delivery.id);
        _error = error.toString();
      });
    }
  }

  Future<void> _cancelDelivery(OrganicDelivery delivery) async {
    if (_busyDeliveries.contains(delivery.id)) return;
    final reasonController = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Cancelar entrega orgánica'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Se cancelará la entrega pendiente de ${delivery.formattedQuantity} y esa cantidad volverá a la disponibilidad interna del lote sin reactivar ofertas cerradas.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              maxLength: 500,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Motivo (opcional)',
                hintText: 'Ej. Reprogramación de retiro',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Cancelar entrega'),
          ),
        ],
      ),
    );
    final reason = reasonController.text.trim();
    reasonController.dispose();
    if (accepted != true || !mounted) return;

    setState(() {
      _busyDeliveries.add(delivery.id);
      _error = null;
      _notice = null;
    });
    try {
      final updated = await _repository.cancel(
        deliveryId: delivery.id,
        revision: delivery.revision,
        reason: reason.isEmpty ? null : reason,
      );
      if (!mounted) return;
      setState(() {
        _busyDeliveries.remove(delivery.id);
        _notice = updated.offerActiveAfter == false
            ? 'Entrega cancelada. La cantidad volvió al saldo interno del lote privado.'
            : 'Entrega cancelada y disponibilidad liberada.';
      });
      unawaited(_refreshAll());
      widget.onDeliveryChanged?.call();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busyDeliveries.remove(delivery.id);
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled || !widget.request.isOrganic || !widget.request.isAccepted) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.primaryDark.withValues(alpha: 0.16),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.inventory_2_outlined,
                    size: 16,
                    color: AppColors.primaryDark,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Entregas orgánicas',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (_canRegister && !_showForm)
                FilledButton.tonalIcon(
                  onPressed: _registering
                      ? null
                      : () => setState(() {
                          _showForm = true;
                          _error = null;
                          if (_quantityController.text.trim().isEmpty) {
                            final avail = widget.organicContext?.availableOrganic;
                            final requested = widget.request.quantity;
                            final initial = (avail != null && requested > avail)
                                ? avail
                                : requested;
                            if (initial > 0) {
                              _quantityController.text = ProductQuantity.format(
                                initial,
                              );
                            }
                          }
                        }),
                  icon: const Icon(Icons.add_circle_outline, size: 16),
                  label: const Text('Registrar entrega'),
                ),
            ],
          ),
          if (_notice != null) ...[
            const SizedBox(height: 8),
            _InlineBanner(
              text: _notice!,
              color: AppColors.primaryDark,
              background: AppColors.primarySurface,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            _InlineBanner(
              text: _error!,
              color: AppColors.warning,
              background: AppColors.warningSurface,
            ),
          ],
          if (_pendingRetry != null && _isProducer && _canWrite) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton(
                  onPressed: _registering ? null : _retryRegister,
                  child: const Text('Reintentar registro'),
                ),
                TextButton(
                  onPressed: _registering
                      ? null
                      : () async {
                          await _repository.clearPending(
                            widget.account,
                            'reg.${widget.request.id}',
                          );
                          if (mounted) setState(() => _pendingRetry = null);
                        },
                  child: const Text('Descartar'),
                ),
              ],
            ),
          ],
          if (_showForm && _canRegister) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _quantityController,
              keyboardType: TextInputType.numberWithOptions(
                decimal: _unit != ProductUnit.unidad,
              ),
              decoration: InputDecoration(
                labelText: _unitLabel.isEmpty
                    ? 'Cantidad a entregar'
                    : 'Cantidad ($_unitLabel)',
                helperText: widget.organicContext?.formattedAvailableOrganic != null
                    ? 'Disponible actual: ${widget.organicContext!.formattedAvailableOrganic} $_unitLabel'
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _observationController,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Observación de entrega (opcional)',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _registering
                      ? null
                      : () => setState(() => _showForm = false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: _registering
                      ? null
                      : () {
                          final qty = _parseAndValidateQuantity(
                            _quantityController.text,
                          );
                          if (qty == null) return;
                          unawaited(
                            _submitRegister(
                              quantity: qty,
                              observation: _observationController.text,
                            ),
                          );
                        },
                  child: Text(
                    _registering ? 'Registrando...' : 'Confirmar registro',
                  ),
                ),
              ],
            ),
          ] else if (_isProducer &&
              !widget.organicContextLoading &&
              widget.organicContext != null &&
              !widget.organicContext!.allowsOrganicDelivery) ...[
            const SizedBox(height: 6),
            Text(
              'Este lote no admite nuevas entregas mientras la oferta esté cerrada o sin saldo. Aún puedes resolver las entregas pendientes.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (_deliveries.isEmpty)
            Text(
              _isProducer
                  ? 'Aún no registras entregas para esta consulta.'
                  : 'El productor aún no ha registrado entregas para esta consulta.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            )
          else
            Column(
              children: [
                for (final item in _deliveries)
                  _DeliveryTile(
                    delivery: item,
                    account: widget.account,
                    busy: _busyDeliveries.contains(item.id),
                    readOnly: widget.readOnly,
                    onConfirm: () => _confirmDelivery(item),
                    onCancel: () => _cancelDelivery(item),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DeliveryTile extends StatelessWidget {
  const _DeliveryTile({
    required this.delivery,
    required this.account,
    required this.busy,
    required this.readOnly,
    required this.onConfirm,
    required this.onCancel,
  });

  final OrganicDelivery delivery;
  final String account;
  final bool busy;
  final bool readOnly;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badgeColor = switch (delivery.status) {
      OrganicDeliveryStatus.pendiente => AppColors.warning,
      OrganicDeliveryStatus.confirmada => AppColors.primaryDark,
      OrganicDeliveryStatus.cancelada => AppColors.textSecondary,
      OrganicDeliveryStatus.unknown => AppColors.textSecondary,
    };
    final date = delivery.updatedAt ?? delivery.createdAt;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: badgeColor.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                delivery.formattedQuantity,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  delivery.statusLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: badgeColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (delivery.observation != null) ...[
            const SizedBox(height: 4),
            Text(delivery.observation!, style: theme.textTheme.bodySmall),
          ],
          if (delivery.cancellationReason != null) ...[
            const SizedBox(height: 4),
            Text(
              'Motivo: ${delivery.cancellationReason!}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (date != null) ...[
            const SizedBox(height: 4),
            Text(
              ChatTimestampFormatter.listLabel(date),
              style: theme.textTheme.labelSmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (!readOnly &&
              (delivery.canConfirm(account) || delivery.canCancel(account))) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (delivery.canCancel(account))
                  OutlinedButton(
                    onPressed: busy ? null : onCancel,
                    child: const Text('Cancelar entrega'),
                  ),
                if (delivery.canConfirm(account))
                  FilledButton(
                    onPressed: busy ? null : onConfirm,
                    child: const Text('Confirmar recepción'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _InlineBanner extends StatelessWidget {
  const _InlineBanner({
    required this.text,
    required this.color,
    required this.background,
  });

  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
      ),
    );
  }
}
