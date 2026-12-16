import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/direct_purchase.dart';
import '../../../products/data/models/product_unit.dart';
import '../../../products/presentation/widgets/purchase_amount_format.dart';
import '../../data/repositories/chat_orders_repository.dart';
import '../../utils/chat_timestamp_formatter.dart';
import '../order_presentation.dart';

/// Mantiene un único pedido dentro de la tarjeta del acuerdo.
class ChatOrderSection extends StatefulWidget {
  const ChatOrderSection({
    super.key,
    required this.deal,
    required this.account,
    required this.name,
    required this.readOnly,
    this.isProducer,
    this.showAmounts = true,
    this.repository,
  }) : agreementId = null,
       initialAction = null;

  /// Mis pedidos conoce el acuerdo persistido y comparte el mismo diario.
  const ChatOrderSection.order({
    super.key,
    required this.agreementId,
    required this.account,
    required this.name,
    required this.readOnly,
    this.isProducer,
    this.showAmounts = false,
    this.repository,
    this.initialAction,
  }) : assert(agreementId != null),
       deal = null;

  final CommercialNegotiation? deal;
  final String? agreementId;
  final String account;
  final String name;
  final bool readOnly;
  final bool? isProducer;
  final bool showAmounts;
  final ChatOrdersRepository? repository;
  final String? initialAction;

  @override
  State<ChatOrderSection> createState() => _ChatOrderSectionState();
}

class _ChatOrderSectionState extends State<ChatOrderSection>
    with WidgetsBindingObserver {
  late final _repository =
      widget.repository ?? ChatOrdersRepository(SupabaseService());
  StreamSubscription<Map<String, dynamic>>? _subscription;
  Map<String, dynamic>? _data;
  bool _pending = false,
      _ready = false,
      _busy = false,
      _dialog = false,
      _fresh = false;
  String? _notice;
  late String? _initialAction = widget.initialAction;
  String get _deal => widget.agreementId ?? widget.deal!.id;
  String get _account => widget.account;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscription = _repository
        .watch(_account, _deal)
        .listen(
          (data) {
            _apply(data);
            // Otra pantalla puede haber confirmado el intento de este acuerdo.
            if (_pending && !_busy && !_dialog) unawaited(_recover());
          },
          onError: (Object error) {
            if (mounted) {
              setState(() {
                _fresh = false;
                _notice = orderOperationMessage(error);
              });
            }
          },
          onDone: () {
            if (mounted) {
              setState(() {
                _data = null;
                _fresh = false;
                _pending = false;
                _ready = false;
              });
            }
          },
        );
    unawaited(_recover());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_recover());
  }

  // Una consulta obsoleta nunca vuelve a habilitar una revisión superada.
  void _apply(Map<String, dynamic> data) {
    if (!mounted) return;
    final previous = _data;
    if (previous?['id_pedido'] != null &&
        (data['id_pedido'] == null ||
            (data['revision'] as int) < (previous!['revision'] as int))) {
      return;
    }
    setState(() {
      _data = data;
      _fresh = true;
    });
  }

  Future<void> _recover({bool retry = false}) => _run(
    () => retry
        ? _repository.retry(_account, _deal)
        : _repository.recover(_account, _deal),
  );

  Future<void> _run(Future<Map<String, dynamic>?> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    Map<String, dynamic>? receipt;
    try {
      receipt = await operation();
      if (mounted && receipt != null) {
        setState(
          () => _notice = receipt!['resultado'] == 'existente'
              ? 'Este acuerdo ya tiene un pedido.'
              : 'Operación confirmada.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _notice = orderOperationMessage(error));
    }
    try {
      final pending = await _repository.pending(_account, _deal);
      if (mounted) {
        setState(() {
          _pending = pending != null;
          _ready = true;
        });
      }
      if (mounted) _apply(await _repository.read(_account, _deal));
    } catch (error) {
      if (mounted) {
        setState(() {
          _fresh = false;
          _notice ??= receipt == null
              ? orderOperationMessage(error)
              : 'Operación confirmada. Actualiza para consultar el estado.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _openInitialAction();
      }
    }
  }

  /// El atajo de Mis pedidos abre el diálogo solo con permisos y revisión recién consultados.
  void _openInitialAction() {
    final action = _initialAction;
    _initialAction = null;
    if (action == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final data = _data;
      if (mounted && data != null && OrderProgress(data).primary == action) {
        unawaited(_action(action, data));
      }
    });
  }

  Future<void> _action(String action, Map<String, dynamic> data) async {
    if (_busy || _dialog || !_ready || !_fresh || _pending || widget.readOnly) {
      return;
    }
    final confirm = action == 'confirmar';
    final proposal = widget.deal?.proposals
        .where((p) => p.id == data['id_propuesta'])
        .firstOrNull;
    if (confirm && proposal == null) return;
    setState(() => _dialog = true);
    try {
      final args = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (_) => _OrderActionDialog(
          action: action,
          data: data,
          proposal: proposal,
          name: widget.name,
        ),
      );
      if (!mounted || args == null || widget.readOnly) return;
      // Si llega otra revisión mientras el diálogo está abierto, vuelve a mostrar el pedido.
      final latest = _data;
      if (!_fresh ||
          latest == null ||
          !OrderProgress(latest).actions.contains(action) ||
          latest['id_pedido'] != data['id_pedido'] ||
          latest['revision'] != data['revision'] ||
          latest['version'] != data['version'] ||
          latest['id_propuesta'] != data['id_propuesta']) {
        setState(
          () => _notice = 'El pedido cambió. Revisa su estado actualizado.',
        );
        return;
      }
      await _run(
        () => _repository.submit(
          _account,
          _deal,
          confirm ? 'agro_confirmar_pedido' : 'agro_operar_pedido',
          confirm
              ? {
                  'p_negociacion': _deal,
                  'p_propuesta': data['id_propuesta'],
                  'p_version': data['version'],
                }
              : {
                  'p_pedido': data['id_pedido'],
                  'p_accion': action,
                  'p_revision': data['revision'],
                  ...args,
                },
        ),
      );
    } finally {
      if (mounted) setState(() => _dialog = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final order = data?['id_pedido'] != null;
    final progress = data == null ? null : OrderProgress(data);
    final proposal = widget.deal?.proposals
        .where((value) => value.id == data?['id_propuesta'])
        .firstOrNull;
    final primary = _fresh && !widget.readOnly && !_pending
        ? switch (progress?.primary) {
            'confirmar' when proposal == null => null,
            final action => action,
          }
        : null;
    final writable =
        _ready && !_busy && !_dialog && !_pending && !widget.readOnly;
    final style = Theme.of(context).textTheme;
    final waiting = progress?.waiting(isProducer: widget.isProducer);
    final rejection = orderRejectionMessage(data?['motivo_confirmacion']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (order) ...[
          const Divider(),
          Text(
            'Pedido · ${orderStatus(progress?.state)}',
            style: style.titleSmall,
          ),
          if (widget.showAmounts && data != null)
            Text(
              '${_quantity(data['cantidad'], data['unidad'])} · '
              'Total acordado ${_amount(data['total'])} ${data['moneda']}',
            ),
          if (progress?.stage != null && progress?.stage != progress?.state)
            Text('Etapa alcanzada: ${orderStatus(progress?.stage)}'),
          if (progress?.contextNote case final note?) Text(note),
          if (data != null) _reservation(data),
        ] else if (data?['estado_acuerdo'] == 'aceptada' &&
            primary == null &&
            !_pending &&
            !widget.readOnly &&
            _fresh)
          Text(
            rejection ??
                (widget.isProducer == true
                    ? 'La confirmación del pedido aún no está disponible'
                    : 'Esperando confirmación del productor'),
          ),
        // Mientras haya un envío pendiente, la única vía es recuperar su recibo.
        if (_pending)
          const Text('Hay una operación pendiente de verificar.')
        else if (_fresh && primary == null && waiting != null)
          Text(waiting, style: style.labelLarge),
        if (_notice case final notice?) Text(notice),
        if (_busy) const LinearProgressIndicator(),
        if (primary != null)
          FilledButton(
            onPressed: writable ? () => _action(primary, data!) : null,
            child: Text(
              primary == 'confirmar' && proposal != null
                  ? '${orderActionLabel(primary)} ${proposal.quantity} ${proposal.unit.symbol}'
                  : orderActionLabel(primary),
            ),
          ),
        Wrap(
          spacing: 6,
          children: [
            if (!widget.readOnly && _fresh && !_pending && progress != null)
              for (final action in progress.secondary)
                TextButton(
                  onPressed: writable ? () => _action(action, data!) : null,
                  child: Text(orderActionLabel(action)),
                ),
            if (order)
              TextButton(
                onPressed: () => _history(data!),
                child: const Text('Detalles e historial'),
              ),
            TextButton(
              onPressed: _busy || _dialog ? null : _recover,
              child: Text(_pending ? 'Consultar recibo' : 'Actualizar pedido'),
            ),
            if (_pending && !widget.readOnly)
              TextButton(
                onPressed: _busy || _dialog
                    ? null
                    : () => _recover(retry: true),
                child: const Text('Reintentar operación original'),
              ),
          ],
        ),
      ],
    );
  }

  /// Muestra la reserva pendiente y las cantidades ya resueltas.
  Widget _reservation(Map<String, dynamic> data) => Wrap(
    spacing: 12,
    children: [
      if (data['comprometido'] case final num reserved when reserved > 0)
        Text('Reservado ${_quantity(reserved, data['unidad'])}'),
      if (data['recuperado'] case final num recovered when recovered > 0)
        Text('Recuperado ${_quantity(recovered, data['unidad'])}'),
      if (data['entregado'] case final num delivered when delivered > 0)
        Text('Entregado ${_quantity(delivered, data['unidad'])}'),
      if (data['perdido'] case final num lost when lost > 0)
        Text('Perdido ${_quantity(lost, data['unidad'])}'),
    ],
  );

  Future<void> _history(Map<String, dynamic> data) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: const Text('Detalles e historial'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${data['nombre']} · ${orderStatus(data['estado'])}'),
          for (final event in OrderProgress(data).events) ...[
            const Divider(),
            Text(
              '${orderActionLabel(event['accion'] as String)} · ${event['propio'] == true ? 'Tú' : 'La otra parte'}',
            ),
            Text(
              ChatTimestampFormatter.dateTimeLabel(
                DateTime.parse(event['fecha'] as String),
              ),
            ),
            Text(
              '${orderStatus(event['anterior'])} → ${orderStatus(event['estado'])}',
            ),
            if (orderIncidentCategory(event['categoria']) case final category?)
              Text(category),
            if (event['motivo'] is String) Text(event['motivo'] as String),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Cerrar'),
        ),
      ],
    ),
  );
}

String _amount(Object? value) => formatPurchaseAmount(value.toString());
String _quantity(Object? value, Object? unit) =>
    '$value ${ProductUnit.fromValue(unit)?.symbol ?? unit ?? ''}'.trim();

/// La estimación viene del servidor y se verifica nuevamente al guardar.
class _OrderActionDialog extends StatefulWidget {
  const _OrderActionDialog({
    required this.action,
    required this.data,
    required this.proposal,
    required this.name,
  });
  final String action;
  final Map<String, dynamic> data;
  final CommercialProposal? proposal;
  final String name;

  @override
  State<_OrderActionDialog> createState() => _OrderActionDialogState();
}

class _OrderActionDialogState extends State<_OrderActionDialog> {
  final _form = GlobalKey<FormState>();
  String _reason = '';
  final _quantities = <String, String>{};
  String? _category;

  // Se puede resolver una parte de la reserva y conservar el resto pendiente.
  double? _parseQuantity(String raw) =>
      RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(raw) ? double.parse(raw) : null;

  String? _validateSettlement(String? input, String field) {
    final raw = input?.trim().replaceAll(',', '.') ?? '';
    final amount = _parseQuantity(raw);
    if (raw.isNotEmpty &&
        (amount == null ||
            (widget.data['unidad'] == 'unidad' &&
                amount != amount.truncate()))) {
      return 'Ingresa una cantidad válida.';
    }
    if (field == 'p_perdida') {
      final total = _quantities.values
          .map((value) => ((_parseQuantity(value) ?? 0) * 100).round())
          .fold(0, (sum, amount) => sum + amount);
      final reserved = widget.data['comprometido'] as num;
      if (total <= 0 || total > (reserved * 100).round()) {
        return 'Ingresa un total mayor que cero y dentro de la reserva.';
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final proposal = widget.proposal;
    final data = widget.data;
    final settlement = action == 'conciliar_cancelacion';
    final incident = action == 'reportar_incidencia';
    final reason = incident || settlement || action == 'solicitar_cancelacion';
    return AlertDialog(
      scrollable: true,
      title: Text(orderActionLabel(action)),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (action == 'confirmar' && proposal != null) ...[
              Text(data['nombre'] as String? ?? widget.name),
              Text(
                'Cantidad pactada: ${proposal.quantity} ${proposal.unit.symbol}',
              ),
              Text(
                'Precio unitario histórico: ${_amount(proposal.price)} ${proposal.currency}',
              ),
              Text(
                'Total acordado: ${_amount(proposal.total)} ${proposal.currency}',
              ),
              Text(
                'Stock libre consultado: ${data['libre']} ${proposal.unit.symbol}',
              ),
              Text(
                'Cantidad por reservar: ${proposal.quantity} ${proposal.unit.symbol}',
              ),
              Text(
                'Saldo libre estimado: ${data['libre_estimado']} ${proposal.unit.symbol}',
              ),
              const Text(
                'Confirmar este pedido reserva inventario. El servidor verifica la disponibilidad al guardar.',
              ),
            ],
            if (!reason && action != 'confirmar')
              Text('Pedido ${orderStatus(data['estado'])}'),
            if (incident)
              DropdownButtonFormField<String>(
                decoration: const InputDecoration(
                  labelText: 'Tipo de incidencia',
                ),
                isExpanded: true,
                items: [
                  for (final entry in orderIncidentCategories.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (value) => _category = value,
                validator: (value) =>
                    value == null ? 'Selecciona un tipo.' : null,
              ),
            if (settlement) ...[
              Text(
                'Reserva pendiente ${_quantity(data['comprometido'], data['unidad'])}',
              ),
              const Text(
                'Lo recuperado vuelve al saldo disponible. La pérdida se descuenta de la reserva.',
              ),
              for (final (field, label) in const [
                ('p_recuperada', 'Recuperación apta'),
                ('p_perdida', 'Pérdida confirmada'),
              ])
                TextFormField(
                  decoration: InputDecoration(
                    labelText: '$label (${data['unidad']})',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (value) =>
                      _quantities[field] = value.trim().replaceAll(',', '.'),
                  validator: (value) => _validateSettlement(value, field),
                ),
            ],
            if (reason)
              TextFormField(
                decoration: const InputDecoration(labelText: 'Motivo'),
                maxLength: 500,
                onChanged: (value) => _reason = value.trim(),
                validator: (_) =>
                    _reason.isEmpty ? 'Describe el motivo.' : null,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Volver'),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, <String, Object?>{
              if (reason) 'p_motivo': _reason,
              if (incident) 'p_categoria': _category,
              if (settlement)
                for (final entry in _quantities.entries)
                  if (entry.value.isNotEmpty) entry.key: entry.value,
            });
          },
          child: const Text('Confirmar'),
        ),
      ],
    );
  }
}
