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
import 'commercial_terms_dialog.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../products/presentation/widgets/purchase_amount_format.dart';
import 'commercial_chat_panel.dart' show commercialActions;
import '../../utils/chat_timestamp_formatter.dart';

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
    return showCommercialTermsSheet(
      context,
      name: widget.request.productName,
      unit: unit,
      quantity:
          proposal?.quantity ?? ProductQuantity.format(widget.request.quantity),
      price: proposal?.price ?? '',
      counter: proposal != null,
      allowMessage: true,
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
        if (_canOffer &&
            _canWrite &&
            !(_snapshot?.negotiations.any(
                  (deal) => deal.status == 'pendiente',
                ) ??
                false))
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
    this.publishedPrice,
  });

  final CommercialNegotiation deal;
  final String account;
  final bool canOffer;
  final bool writable;
  final void Function(String, CommercialProposal) onAction;
  final String? publishedPrice;

  String _status(String status) => switch (status) {
    'aceptada' => 'Aceptada',
    'rechazada' => 'Rechazada',
    'cancelada' => 'Cancelada',
    'sustituida' => 'Propuesta reemplazada',
    'pendiente' => 'Pendiente',
    _ => 'Estado no disponible',
  };

  Widget _proposal(
    BuildContext context,
    CommercialProposal proposal, {
    required bool current,
  }) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final status = current ? deal.status : proposal.status;
    final color = switch (status) {
      'aceptada' => colors.onPrimaryContainer,
      'rechazada' => colors.error,
      'pendiente' => AppColors.warningText,
      _ => colors.onSurfaceVariant,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: status == 'pendiente'
                    ? AppColors.warningSurface
                    : status == 'aceptada'
                    ? colors.primaryContainer
                    : colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                current && status == 'pendiente' && proposal.version > 1
                    ? (proposal.authorId == account
                          ? 'Contraoferta enviada'
                          : 'Contraoferta recibida')
                    : _status(status),
                style: text.labelLarge?.copyWith(color: color),
              ),
            ),
          ),
          Text(
            '${proposal.authorId == null
                ? 'Autor no disponible'
                : proposal.authorId == account
                ? 'Tu propuesta'
                : 'Propuesta de la otra parte'}${proposal.createdAt == null ? '' : ' · ${ChatTimestampFormatter.dateTimeLabel(proposal.createdAt!)}'}',
            style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 20,
            runSpacing: 4,
            children: [
              Text('Cantidad: ${proposal.quantity} ${proposal.unit.symbol}'),
              Text(
                'Precio propuesto: ${formatPurchaseAmount(proposal.price)} ${proposal.currency}/${proposal.unit.symbol}',
              ),
            ],
          ),
          if (current && publishedPrice != null)
            Text(
              'Precio publicado: ${formatPurchaseAmount(publishedPrice!)} ${proposal.currency}/${proposal.unit.symbol}',
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: EdgeInsets.all(current ? 10 : 0),
            decoration: current
                ? BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  )
                : null,
            child: Text(
              'Total ${formatPurchaseAmount(proposal.total)} ${proposal.currency}',
              style: text.titleSmall?.copyWith(
                color: current
                    ? colors.onPrimaryContainer
                    : colors.onSurfaceVariant,
              ),
            ),
          ),
          if (proposal.observation case final observation?
              when observation.isNotEmpty)
            Text(observation, style: text.bodySmall),
          if (current && deal.status == 'aceptada' && !ped01Enabled) ...[
            const SizedBox(height: 8),
            const Text(
              'Acuerdo aceptado. Coordinen los siguientes pasos en el chat; aún no confirma una reserva.',
            ),
          ],
          if (current && writable)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final action in commercialActions(
                  deal,
                  proposal,
                  account,
                  canOffer: canOffer,
                ))
                  if (action == 'aceptar')
                    FilledButton(
                      onPressed: () => onAction(action, proposal),
                      child: const Text('Aceptar'),
                    )
                  else if (action == 'contraofertar')
                    OutlinedButton(
                      onPressed: () => onAction(action, proposal),
                      child: const Text('Contraofertar'),
                    )
                  else
                    TextButton(
                      onPressed: () => onAction(action, proposal),
                      child: Text(
                        action == 'rechazar'
                            ? 'Rechazar'
                            : 'Cancelar propuesta',
                      ),
                    ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = deal.proposals
        .where((p) => p.id == deal.currentProposalId)
        .firstOrNull;
    final history =
        deal.proposals.where((p) => p.id != deal.currentProposalId).toList()
          ..sort((a, b) => b.version.compareTo(a.version));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (current != null) _proposal(context, current, current: true),
        if (history.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            title: Text(
              'Ver historial (${history.length})',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            children: [
              for (final proposal in history)
                _proposal(context, proposal, current: false),
            ],
          ),
      ],
    );
  }
}
