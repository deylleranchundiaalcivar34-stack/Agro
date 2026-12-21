import '../../../../core/router/navigation.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../products/data/models/agricultural_product.dart';
import '../../../products/data/models/direct_purchase.dart';
import '../../../products/presentation/viewmodels/direct_purchase_viewmodel.dart';
import '../../../products/presentation/viewmodels/products_viewmodel.dart';
import '../../../products/presentation/views/direct_purchase_view.dart';
import '../../data/models/chat_conversation.dart';

/// Calcula acciones visibles. PostgreSQL sigue autorizando cada transición.
List<String> commercialActions(
  CommercialNegotiation deal,
  CommercialProposal proposal,
  String account, {
  required bool canOffer,
}) {
  if (deal.status != 'pendiente' ||
      deal.currentProposalId != proposal.id ||
      proposal.status != 'pendiente' ||
      proposal.authorId == null) {
    return const [];
  }
  if (proposal.authorId == account) return const ['cancelar'];
  return [
    if (deal.canAccept) 'aceptar',
    'rechazar',
    if (canOffer) 'contraofertar',
  ];
}

/// Entrada separada de la línea temporal y de las suscripciones de mensajes.
class CommercialChatButton extends StatelessWidget {
  const CommercialChatButton({super.key, required this.chat});
  final ChatConversation chat;

  @override
  Widget build(BuildContext context) {
    if (!commercialNegotiationEnabled) return const SizedBox.shrink();
    final account = context.select<AuthViewModel, String?>((auth) {
      final id = auth.currentUser?.id;
      return id != null &&
              isDirectPurchaseAccount(auth, id) &&
              (chat.interestedUserId == id || chat.producerId == id)
          ? id
          : null;
    });
    if (account == null) return const SizedBox.shrink();
    return TextButton.icon(
      icon: const Icon(Icons.handshake_outlined),
      label: const Text('Propuestas comerciales'),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => FractionallySizedBox(
          heightFactor: .88,
          child: _CommercialChatPanel(chat: chat, account: account),
        ),
      ),
    );
  }
}

class _CommercialChatPanel extends StatefulWidget {
  const _CommercialChatPanel({required this.chat, required this.account});
  final ChatConversation chat;
  final String account;

  @override
  State<_CommercialChatPanel> createState() => _CommercialChatPanelState();
}

class _CommercialChatPanelState extends State<_CommercialChatPanel> {
  late final AuthViewModel _auth;
  late final ProductsViewModel _products;
  late final DirectPurchaseViewModel _writer;
  List<CommercialNegotiation> _deals = const [];
  AgriculturalProduct? _product;
  String? _error;
  String? _operationMessage;
  bool _loading = false;
  bool _dialog = false;
  bool _invalidated = false;
  int _revision = 0;

  bool get _active =>
      mounted &&
      !_invalidated &&
      isDirectPurchaseAccount(_auth, widget.account);

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthViewModel>()..addListener(_sessionChanged);
    _products = context.read<ProductsViewModel>();
    _writer = _products.directPurchaseFor(
      widget.account,
      widget.chat.productId,
      eligibleSession: () => _active,
    );
    _reload();
  }

  void _sessionChanged() {
    if (!mounted ||
        _invalidated ||
        isDirectPurchaseAccount(_auth, widget.account)) {
      return;
    }
    _writer.invalidateSession();
    setState(() => _invalidated = true);
  }

  @override
  void dispose() {
    _auth.removeListener(_sessionChanged);
    _writer.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (!_active) return;
    final revision = ++_revision;
    bool current() => _active && _revision == revision;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final deals = await _products.readChatNegotiations(
        widget.account,
        widget.chat.id,
        current,
      );
      if (!current()) return;
      setState(() => _deals = deals);
      // Un producto retirado no invalida las tarjetas que ya están autorizadas.
      try {
        final product = await _products.getProduct(widget.chat.productId);
        if (current()) setState(() => _product = product);
      } catch (_) {
        if (current()) setState(() => _product = null);
      }
      if (current() && !kIsWeb) await _writer.load();
    } on PostgrestException catch (failure) {
      if (current()) {
        setState(
          () => _error = switch (failure.code) {
            'PGRST202' || '42883' => 'Las propuestas comerciales todavía no están disponibles en el servidor.',
            '42501' => 'Esta sesión no tiene acceso a las propuestas.',
            _ => 'No se pudieron consultar las propuestas. Reintenta.',
          },
        );
      }
    } catch (_) {
      if (current()) {
        setState(
          () => _error =
              'No se pudieron consultar las propuestas. Revisa tu conexión.',
        );
      }
    } finally {
      if (current()) setState(() => _loading = false);
    }
  }

  bool get _available {
    final product = _product;
    return product != null && canNegotiateProduct(product, '');
  }

  @override
  Widget build(BuildContext context) {
    if (!_active) {
      return const Center(child: Text('La sesión comercial cambió.'));
    }
    return ListenableBuilder(
      listenable: _writer,
      builder: (context, _) {
        final pending = _writer.pending;
        final canWrite =
            !kIsWeb &&
            _writer.journalReady &&
            !_loading &&
            !_writer.busy &&
            !_dialog &&
            pending == null;
        return Column(
          children: [
            ListTile(
              title: const Text('Propuestas comerciales'),
              subtitle: Text(widget.chat.productName),
              trailing: IconButton(
                tooltip: 'Actualizar propuestas',
                onPressed: _loading || _writer.busy ? null : _reload,
                icon: const Icon(Icons.refresh),
              ),
            ),
            if (_loading || _writer.busy) const LinearProgressIndicator(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_error case final error?) Text(error),
                  if (_operationMessage case final message?) Text(message),
                  if (_writer.error case final error?) Text(error),
                  if (_writer.receipt != null)
                    const Text('Operación confirmada.'),
                  if (pending != null && pending.chatId == widget.chat.id)
                    OutlinedButton(
                      onPressed: _loading || _writer.busy || _dialog
                          ? null
                          : _recover,
                      child: Text(
                        _writer.receipt == null
                            ? (pending.usesV2
                                  ? 'Reintentar operación comercial original'
                                  : 'Consultar recibo legado')
                            : 'Actualizar operación confirmada',
                      ),
                    ),
                  if (pending != null && pending.chatId != widget.chat.id)
                    const Text(
                      'Resuelve primero la operación pendiente en la conversación donde se inició.',
                    ),
                  if (canWrite &&
                      _available &&
                      widget.account == widget.chat.interestedUserId)
                    OutlinedButton(
                      onPressed: _create,
                      child: const Text('Negociar precio'),
                    ),
                  if (!_loading && _error == null && _deals.isEmpty)
                    const Text(
                      'Esta conversación todavía no tiene propuestas comerciales.',
                    ),
                  for (final deal in _deals)
                    for (final proposal in deal.proposals.reversed)
                      CommercialProposalCard(
                        key: ValueKey(proposal.id),
                        product: widget.chat.productName,
                        deal: deal,
                        proposal: proposal,
                        author: proposal.authorId == widget.account
                            ? 'Tú'
                            : (widget.chat.participantName ?? 'La otra parte'),
                        actions: canWrite
                            ? commercialActions(
                                deal,
                                proposal,
                                widget.account,
                                canOffer: _available,
                              )
                            : const [],
                        onAction: (action) => _respond(deal, proposal, action),
                      ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _create() async {
    if (!_active || _dialog || _writer.pending != null) return;
    setState(() => _dialog = true);
    try {
      final model = _products.directPurchaseFor(
        widget.account,
        widget.chat.productId,
        eligibleSession: () => _active,
        product: _product,
        negotiated: true,
      );
      await Navigator.of(context, rootNavigator: true).push<void>(
        AgroPageRoute(builder: (_) => DirectPurchaseView(model: model)),
      );
      if (_active) await _reload();
    } finally {
      if (mounted) setState(() => _dialog = false);
    }
  }

  Future<void> _respond(
    CommercialNegotiation deal,
    CommercialProposal proposal,
    String action,
  ) async {
    if (!_active || _dialog || _writer.busy || _writer.pending != null) return;
    setState(() => _dialog = true);
    try {
      final product = _product;
      (String, String, String)? terms;
      if (action == 'contraofertar') {
        if (product == null || !_available) return;
        terms = await showDialog<(String, String, String)>(
          context: context,
          builder: (_) => _CounterofferDialog(product: product, model: _writer),
        );
        if (terms == null) return;
      } else if (!await _confirm(_actionLabel(action))) {
        return;
      }
      if (!_active) return;
      await _writer.submitAction(
        action: action,
        chatId: widget.chat.id,
        productName: widget.chat.productName,
        deal: deal,
        version: proposal,
        terms: terms == null ? null : product,
        quantity: terms?.$1,
        price: terms?.$2,
        observation: terms?.$3 ?? '',
      );
      if (_active) await _afterAction();
    } finally {
      if (mounted) setState(() => _dialog = false);
    }
  }

  Future<bool> _confirm(String label) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(label),
          content: const Text(
            'Confirma esta acción sobre la propuesta revisada.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Volver'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _recover() async {
    if (!_active || _dialog || _writer.pending?.chatId != widget.chat.id) {
      return;
    }
    setState(() => _dialog = true);
    try {
      if (_writer.receipt == null &&
          _writer.pending?.usesV2 == true &&
          !await _confirm('Reintentar operación original')) {
        return;
      }
      if (!_active) return;
      await _writer.recover();
      if (_active) await _afterAction();
    } finally {
      if (mounted) setState(() => _dialog = false);
    }
  }

  Future<void> _afterAction() async {
    final error = _writer.error;
    final confirmed = _writer.receipt != null;
    if (confirmed && _writer.pending == null) {
      _writer.releaseCompleted();
    }
    await _reload();
    if (_active) {
      setState(
        () => _operationMessage =
            error ?? (confirmed ? 'Operación confirmada.' : null),
      );
    }
  }
}

/// Las tarjetas muestran la propuesta del servidor y preservan las versiones previas.
class CommercialProposalCard extends StatelessWidget {
  const CommercialProposalCard({
    super.key,
    required this.product,
    required this.deal,
    required this.proposal,
    required this.author,
    required this.actions,
    required this.onAction,
  });

  final String product;
  final CommercialNegotiation deal;
  final CommercialProposal proposal;
  final String author;
  final List<String> actions;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(product, style: Theme.of(context).textTheme.titleMedium),
          Text(
            deal.origin == 'precio_publicado'
                ? 'Solicitud al precio publicado'
                : 'Precio negociado',
          ),
          Text('Versión ${proposal.version} · $author'),
          if (proposal.createdAt case final date?)
            Text(
              MaterialLocalizations.of(context)
                  .formatMediumDate(date.toLocal()),
            ),
          Text(
            'Cantidad: ${proposal.quantity.replaceFirst('.', ',')} ${proposal.unit.symbol}',
          ),
          Text(
            'Precio unitario: ${proposal.currency} ${proposal.price.replaceFirst('.', ',')}',
          ),
          Text(
            'Total: ${proposal.currency} ${proposal.total.replaceFirst('.', ',')}',
          ),
          if (proposal.observation case final note?)
            Text('Observaciones: $note'),
          Text(switch (proposal.status) {
            'pendiente' => 'Pendiente de respuesta',
            'sustituida' => 'Sustituida por contraoferta',
            'aceptada' => 'Acuerdo alcanzado · pedido sin confirmar',
            'rechazada' => 'Rechazada',
            'cancelada' => 'Cancelada',
            _ => proposal.status,
          }),
          if (actions.isNotEmpty)
            Wrap(
              spacing: 4,
              children: [
                for (final action in actions)
                  TextButton(
                    onPressed: () => onAction(action),
                    child: Text(_actionLabel(action)),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}

String _actionLabel(String action) => switch (action) {
  'aceptar' => 'Aceptar',
  'rechazar' => 'Rechazar',
  'contraofertar' => 'Contraofertar',
  _ => 'Cancelar propuesta',
};

/// La contraoferta confirma una nueva versión con los datos revisados del producto.
class _CounterofferDialog extends StatefulWidget {
  const _CounterofferDialog({required this.product, required this.model});
  final AgriculturalProduct product;
  final DirectPurchaseViewModel model;

  @override
  State<_CounterofferDialog> createState() => _CounterofferDialogState();
}

class _CounterofferDialogState extends State<_CounterofferDialog> {
  final _form = GlobalKey<FormState>();
  String _quantity = '', _price = '', _note = '';

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final price = _price.trim().replaceAll(',', '.');
    final validPrice = isCommercialPrice(price);
    final validQuantity =
        validPrice &&
        widget.model.validateQuantity(_quantity, product, price: price) == null;
    final cents = validQuantity
        ? estimatePurchaseCents(_quantity.trim(), price)
        : null;
    return AlertDialog(
      title: const Text('Contraofertar'),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${product.name} · ${product.phaseName}'),
            Text(
              '${product.isPresale ? 'Proyección' : 'Disponible'}: ${product.quantityWithUnit}',
            ),
            TextFormField(
              keyboardType: TextInputType.numberWithOptions(
                decimal: product.unit?.value != 'unidad',
              ),
              decoration: InputDecoration(
                labelText: 'Cantidad (${product.unit?.symbol})',
              ),
              onChanged: (value) => setState(() => _quantity = value),
              validator: (value) => widget.model.validateQuantity(
                value,
                product,
                price: validPrice ? price : '1',
              ),
            ),
            TextFormField(
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Precio unitario (USD)',
              ),
              onChanged: (value) => setState(() => _price = value),
              validator: (_) => validPrice
                  ? null
                  : 'Usa un precio positivo de hasta cuatro decimales.',
            ),
            if (cents != null)
              Text(
                'Importe estimado: USD ${cents ~/ BigInt.from(100)},${(cents % BigInt.from(100)).toString().padLeft(2, '0')}',
              ),
            TextFormField(
              decoration: const InputDecoration(
                labelText: 'Observaciones (opcional)',
              ),
              maxLength: 500,
              onChanged: (value) => _note = value,
              validator: (value) => (value ?? '').trim().runes.length > 500
                  ? 'Usa hasta 500 caracteres.'
                  : null,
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
            if (_form.currentState!.validate()) {
              Navigator.pop(context, (_quantity, price, _note));
            }
          },
          child: const Text('Confirmar contraoferta'),
        ),
      ],
    );
  }
}
