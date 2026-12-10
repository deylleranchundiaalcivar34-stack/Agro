import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/direct_purchase.dart';
import '../../../products/presentation/widgets/purchase_amount_format.dart';
import '../../data/repositories/chat_orders_repository.dart';
import '../../utils/chat_timestamp_formatter.dart';

/// Mantiene un único pedido dentro de la tarjeta del acuerdo.
class ChatOrderSection extends StatefulWidget {
  const ChatOrderSection({
    super.key,
    required this.deal,
    required this.account,
    required this.name,
    required this.readOnly,
    this.repository,
  }) : agreementId = null;

  /// Mis pedidos conoce el acuerdo persistido y comparte el mismo diario.
  const ChatOrderSection.order({
    super.key,
    required this.agreementId,
    required this.account,
    required this.name,
    required this.readOnly,
    this.repository,
  }) : assert(agreementId != null),
       deal = null;

  final CommercialNegotiation? deal;
  final String? agreementId;
  final String account;
  final String name;
  final bool readOnly;
  final ChatOrdersRepository? repository;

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
                _notice = _message(error);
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

  String _message(Object failure) =>
      switch (failure is PostgrestException ? failure.code : null) {
        '40001' => 'El pedido cambió. Revisa su estado actualizado.',
        '23514' => 'Revisa el stock disponible, la cantidad pendiente o el estado del pedido.',
        '42501' => 'Tu cuenta no tiene autorización para esta acción.',
        'PGRST202' ||
        '42883' => 'Los pedidos todavía no están disponibles en el servidor.',
        '23505' => 'La clave ya se usó con otros datos.',
        '22023' => 'Revisa los datos ingresados para el pedido.',
        _ => 'No se pudo verificar la operación. Consulta el recibo o revisa la conexión.',
      };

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
      if (mounted) setState(() => _notice = _message(error));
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
              ? _message(error)
              : 'Operación confirmada. Actualiza para consultar el estado.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
                  'p_accion':
                      const ['recuperar', 'registrar_perdida'].contains(action)
                      ? 'conciliar_cancelacion'
                      : action,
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
    final actions = _fresh
        ? ((data?['acciones'] as List?)?.cast<String>() ?? const <String>[])
              .where((action) => action != 'confirmar' || widget.deal != null)
              .toList()
        : const <String>[];
    final writable =
        _ready && !_busy && !_dialog && !_pending && !widget.readOnly;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (order) ...[
          const Divider(),
          Text(
            'Pedido · ${_status(data!['estado'])}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text('${data['nombre']} · ${data['cantidad']} ${data['unidad']}'),
          Text(
            'Precio unitario ${_amount(data['precio'])} ${data['moneda']} · Total ${_amount(data['total'])} ${data['moneda']}',
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: switch (data['etapa']) {
              'entregado' => 1,
              'en_entrega' => .75,
              'en_preparacion' => .5,
              _ => .25,
            },
          ),
          if (data['etapa'] != data['estado'])
            Text('Etapa alcanzada: ${_status(data['etapa'])}'),
          Text(
            'Comprometido ${data['comprometido']} · Recuperado ${data['recuperado']} · '
            'Entregado ${data['entregado']} · Perdido ${data['perdido']}',
          ),
        ] else if (data?['estado_acuerdo'] == 'aceptada' &&
            !actions.contains('confirmar'))
          const Text('Pendiente de confirmación del productor'),
        if (_notice case final notice?) Text(notice),
        if (_busy) const LinearProgressIndicator(),
        Wrap(
          spacing: 6,
          children: [
            if (!widget.readOnly)
              for (final action in actions.expand(
                (action) => action == 'conciliar_cancelacion'
                    ? ['recuperar', 'registrar_perdida']
                    : [action],
              ))
                TextButton(
                  onPressed: writable ? () => _action(action, data!) : null,
                  child: Text(_label(action)),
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

  Future<void> _history(Map<String, dynamic> data) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: const Text('Detalles e historial'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${data['nombre']} · ${_status(data['estado'])}'),
          for (final event in (data['eventos'] as List).reversed) ...[
            const Divider(),
            Text(
              '${_label(event['accion'] as String)} · ${event['propio'] == true ? 'Tú' : 'La otra parte'}',
            ),
            Text(
              ChatTimestampFormatter.dateTimeLabel(
                DateTime.parse(event['fecha'] as String),
              ),
            ),
            Text('${_status(event['anterior'])} → ${_status(event['estado'])}'),
            if (event['categoria'] is String)
              Text(_categories[event['categoria']] ?? ''),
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
  String _reason = '', _quantity = '';
  String? _category;

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final proposal = widget.proposal;
    final data = widget.data;
    final settlement = action == 'recuperar' || action == 'registrar_perdida';
    final incident = action == 'reportar_incidencia';
    final reason = incident || settlement || action == 'solicitar_cancelacion';
    return AlertDialog(
      scrollable: true,
      title: Text(_label(action)),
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
              Text('Pedido ${_status(data['estado'])}'),
            if (incident)
              DropdownButtonFormField<String>(
                decoration: const InputDecoration(
                  labelText: 'Tipo de incidencia',
                ),
                isExpanded: true,
                items: [
                  for (final entry in _categories.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (value) => _category = value,
                validator: (value) =>
                    value == null ? 'Selecciona un tipo.' : null,
              ),
            if (settlement)
              TextFormField(
                decoration: InputDecoration(
                  labelText: 'Cantidad (${data['unidad']})',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (value) =>
                    _quantity = value.trim().replaceAll(',', '.'),
                validator: (_) {
                  final amount = double.tryParse(_quantity);
                  if (!RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(_quantity) ||
                      amount == null ||
                      amount <= 0 ||
                      amount > (data['comprometido'] as num) ||
                      (data['unidad'] == 'unidad' &&
                          amount != amount.truncate())) {
                    return 'Ingresa una cantidad válida dentro de la reserva.';
                  }
                  return null;
                },
              ),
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
                (action == 'recuperar' ? 'p_recuperada' : 'p_perdida'):
                    _quantity,
            });
          },
          child: const Text('Confirmar'),
        ),
      ],
    );
  }
}

const _categories = {
  'transporte': 'Transporte',
  'via_cerrada': 'Vía cerrada o derrumbe',
  'clima': 'Clima',
  'dano_producto': 'Daño del producto',
  'comprador_no_disponible': 'Comprador no disponible',
  'otro': 'Otro',
};

String _status(Object? state) => switch (state) {
  'confirmado' => 'Confirmado',
  'en_preparacion' => 'En preparación',
  'en_entrega' => 'En entrega',
  'con_incidencia' => 'Con incidencia',
  'cancelacion_solicitada' => 'Cancelación solicitada',
  'cancelado' => 'Cancelado',
  'entregado' => 'Entregado',
  _ => '',
};

String _label(String action) => switch (action) {
  'confirmar' => 'Confirmar pedido',
  'preparar' => 'Iniciar preparación',
  'despachar' => 'Iniciar entrega',
  'confirmar_recepcion' => 'Confirmar recepción',
  'reportar_incidencia' => 'Reportar incidencia',
  'reanudar' => 'Reanudar operación',
  'solicitar_cancelacion' => 'Solicitar cancelación',
  'autorizar_cancelacion' => 'Autorizar cancelación',
  'recuperar' => 'Registrar recuperación apta',
  'registrar_perdida' => 'Registrar pérdida confirmada',
  'conciliar_cancelacion' => 'Conciliar cancelación',
  _ => action,
};
