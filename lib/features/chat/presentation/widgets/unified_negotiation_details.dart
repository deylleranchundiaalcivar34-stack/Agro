import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/direct_purchase.dart';
import '../../../products/data/models/product_quantity.dart';
import '../../../products/data/models/product_unit.dart';
import '../../data/models/contact_request.dart';
import '../../data/models/unified_chat.dart' show ped01Enabled;
import '../../data/repositories/unified_negotiations_repository.dart';
import 'chat_order_section.dart';
import 'commercial_chat_panel.dart' show commercialActions;

/// Agrega las propuestas dentro de la tarjeta que ya identifica el producto.
class UnifiedNegotiationDetails extends StatefulWidget {
  const UnifiedNegotiationDetails({
    super.key,
    required this.request,
    required this.account,
    required this.readOnly,
    this.negotiationId,
    this.supabaseService,
    this.storage,
    this.changes,
  });

  final ContactRequest request;
  final String account;
  final bool readOnly;
  final String? negotiationId;
  final SupabaseService? supabaseService;
  final SharedPreferencesAsync? storage;
  final Stream<void>? changes;

  @override
  State<UnifiedNegotiationDetails> createState() =>
      _UnifiedNegotiationDetailsState();
}

class _UnifiedNegotiationDetailsState extends State<UnifiedNegotiationDetails> {
  late final _repository = UnifiedNegotiationsRepository(
    widget.supabaseService ?? SupabaseService(),
    storage: widget.storage,
  );
  StreamSubscription<UnifiedNegotiationsSnapshot>? _events;
  UnifiedNegotiationsSnapshot? _snapshot;
  Map<String, Object?>? _retry;
  String? _error;
  bool _busy = false;
  bool _journalReady = false;

  bool get _canWrite =>
      !widget.readOnly &&
      (widget.account == widget.request.buyerId ||
          widget.account == widget.request.recipientId);
  bool get _canOffer => _snapshot?.canOffer == true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadJournal());
    _events = _repository
        .watch(
          widget.account,
          widget.request.id,
          changes: widget.changes,
        )
        .listen(
          (snapshot) {
            if (mounted) {
              setState(() {
                _snapshot = snapshot;
                if (_journalReady && _retry == null) _error = null;
              });
            }
          },
          onError: (Object failure) {
            if (mounted) setState(() => _error = _messageFor(failure));
          },
        );
  }

  // Al abrir se lee el diario; el envío solo ocurre al pulsar reintentar.
  Future<void> _loadJournal() async {
    try {
      final pending = await _repository.pending(
        widget.account,
        widget.request.id,
      );
      if (mounted) {
        setState(() {
          _retry = pending;
          _journalReady = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo revisar la propuesta guardada.');
      }
    }
  }

  @override
  void dispose() {
    unawaited(_events?.cancel());
    super.dispose();
  }

  String _messageFor(Object failure) {
    final code = failure is PostgrestException ? failure.code : null;
    return switch (code) {
      'PGRST202' || '42883' => 'Las propuestas todavía no están disponibles.',
      '42501' => 'Tu cuenta no puede realizar esta operación.',
      'P0001' ||
      '23514' => 'Revisa la propuesta, la fase y la disponibilidad vigentes.',
      '22023' || '23505' => 'Revisa las condiciones de la propuesta.',
      _ => 'No se pudo confirmar. Revisa tu conexión.',
    };
  }

  // Los reintentos explícitos conservan los datos y la clave de la operación.
  Future<void> _send(Map<String, Object?> arguments) async {
    if (!_canWrite || !_journalReady || _busy) return;
    final retrying = _retry != null;
    setState(() {
      _busy = true;
      _error = null;
    });
    var confirmed = false;
    try {
      await _repository.send(widget.account, arguments);
      confirmed = true;
      if (!mounted) return;
      setState(() => _retry = null);
      final fresh = await _repository.read(widget.account, widget.request.id);
      if (mounted) setState(() => _snapshot = fresh);
    } catch (failure) {
      if (!mounted) return;
      final code = failure is PostgrestException ? failure.code : null;
      final rejectedInitialAttempt =
          !retrying &&
          const {
            'PGRST202',
            '42883',
            '42501',
            'P0001',
            '23514',
            '22023',
            '23505',
          }.contains(code);
      setState(() {
        _error = confirmed
            ? 'Operación confirmada. Falta actualizar el historial.'
            : _messageFor(failure);
        _retry = confirmed || rejectedInitialAttempt ? null : arguments;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _act(
    String action, [
    CommercialNegotiation? deal,
    CommercialProposal? proposal,
  ]) async {
    if (!_canWrite ||
        !_journalReady ||
        _busy ||
        _retry != null ||
        _snapshot == null) {
      return;
    }
    final snapshot = _snapshot!;
    final unit = ProductUnit.fromValue(snapshot.unit);
    final args = <String, Object?>{
      'p_accion': action,
      'p_solicitud': widget.request.id,
      if (deal != null) 'p_negociacion': deal.id,
      if (proposal != null) 'p_propuesta': proposal.id,
      if (proposal != null) 'p_version': proposal.version,
      if (action == 'crear' ||
          action == 'contraofertar' ||
          action == 'aceptar') ...{
        'p_unidad': snapshot.unit,
        'p_fase': snapshot.phase,
      },
    };
    if (action == 'crear' || action == 'contraofertar') {
      if (!_canOffer || unit == null) return;
      setState(() => _busy = true);
      final values = await _terms(unit, proposal);
      if (!mounted) return;
      setState(() => _busy = false);
      if (values == null) return;
      args.addAll(values);
    }
    await _send(args);
  }

  Future<Map<String, String>?> _terms(
    ProductUnit unit,
    CommercialProposal? proposal,
  ) {
    final form = GlobalKey<FormState>();
    var quantity =
        proposal?.quantity ?? ProductQuantity.format(widget.request.quantity);
    var price = proposal?.price ?? '';
    String normalize(String input) => input.trim().replaceAll(',', '.');
    return showDialog<Map<String, String>>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(proposal == null ? 'Nueva propuesta' : 'Contraoferta'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.request.productName),
              TextFormField(
                initialValue: quantity,
                decoration: InputDecoration(
                  labelText: 'Cantidad (${unit.symbol})',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) =>
                    ProductQuantity.validate(value, unit: unit),
                onChanged: (value) => quantity = value,
              ),
              TextFormField(
                initialValue: price,
                decoration: const InputDecoration(
                  labelText: 'Precio unitario (USD)',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) => isCommercialPrice(normalize(value ?? ''))
                    ? null
                    : 'Ingresa un precio positivo con hasta 4 decimales.',
                onChanged: (value) => price = value,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.of(dialog).pop({
                  'p_cantidad': normalize(quantity),
                  'p_precio': normalize(price),
                });
              }
            },
            child: const Text('Enviar propuesta'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    final retry = _retry;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_error case final error?) Text(error),
        if (_busy) const LinearProgressIndicator(),
        if (retry != null)
          TextButton(
            onPressed: _busy ? null : () => _send(retry),
            child: const Text('Reintentar la operación original'),
          ),
        if (_canOffer && _canWrite)
          OutlinedButton(
            onPressed: !_journalReady || _busy || retry != null
                ? null
                : () => _act('crear'),
            child: const Text('Proponer condiciones'),
          ),
        if (snapshot != null)
          for (final deal in snapshot.negotiations.where(
            (deal) =>
                widget.negotiationId == null || deal.id == widget.negotiationId,
          )) ...[
            CommercialProposalHistory(
              deal: deal,
              account: widget.account,
              canOffer: _canOffer,
              writable: _canWrite && _journalReady && !_busy && retry == null,
              onAction: (action, proposal) => _act(action, deal, proposal),
            ),
            if (ped01Enabled && deal.status == 'aceptada')
              ChatOrderSection(
                key: ValueKey((widget.account, deal.id)),
                deal: deal,
                account: widget.account,
                name: widget.request.productName,
                readOnly: !_canWrite,
                isProducer: widget.account == widget.request.recipientId,
                showAmounts: false,
              ),
          ],
      ],
    );
  }
}

/// Conserva visibles las versiones anteriores y sus importes del servidor.
class CommercialProposalHistory extends StatelessWidget {
  const CommercialProposalHistory({
    super.key,
    required this.deal,
    required this.account,
    required this.canOffer,
    required this.writable,
    required this.onAction,
  });

  final CommercialNegotiation deal;
  final String account;
  final bool canOffer;
  final bool writable;
  final void Function(String, CommercialProposal) onAction;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final proposal in deal.proposals) ...[
        const Divider(),
        Text(
          'Propuesta ${proposal.version} · ${proposal.status}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(
          '${proposal.quantity} ${proposal.unit.symbol} × ${proposal.price} ${proposal.currency}',
        ),
        Text('Total ${proposal.total} ${proposal.currency}'),
        if (proposal.observation case final observation?) Text(observation),
        if (writable)
          Wrap(
            spacing: 8,
            children: [
              for (final action in commercialActions(
                deal,
                proposal,
                account,
                canOffer: canOffer,
              ))
                TextButton(
                  onPressed: () => onAction(action, proposal),
                  child: Text(switch (action) {
                    'aceptar' => 'Aceptar propuesta',
                    'rechazar' => 'Rechazar propuesta',
                    'cancelar' => 'Cancelar propuesta',
                    _ => 'Contraofertar',
                  }),
                ),
            ],
          ),
      ],
    ],
  );
}
