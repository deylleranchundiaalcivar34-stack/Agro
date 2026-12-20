import '../../../../core/router/navigation.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../products/data/models/agricultural_product.dart';
import '../../data/models/contact_request.dart';
import '../../data/repositories/contact_requests_repository.dart';
import 'contact_request_form_sheet.dart';

/// Presenta el estado de la consulta de la cuenta para un solo producto.
class ContactProducerButton extends StatefulWidget {
  const ContactProducerButton({
    super.key,
    required this.account,
    required this.productId,
    this.product,
    this.asFooter = false,
    this.secondary = false,
    this.repository,
  });

  final String account;
  final String productId;
  final AgriculturalProduct? product;
  final bool asFooter;
  final bool secondary;
  final ContactRequestsRepository? repository;

  @override
  State<ContactProducerButton> createState() => _ContactProducerButtonState();
}

class _ContactProducerButtonState extends State<ContactProducerButton>
    with WidgetsBindingObserver {
  late final _repository =
      widget.repository ??
      ContactRequestsRepository(supabaseService: SupabaseService());
  StreamSubscription<void>? _changes;
  ContactRequest? _request;
  int _verification = 0;
  bool _loading = true;
  bool _failed = false;
  bool _opening = false;

  bool get _ownsProduct => widget.product?.producerId == widget.account;

  bool get _canSend {
    final product = widget.product;
    return product != null &&
        !_ownsProduct &&
        product.isPublished &&
        product.availableQuantity > 0 &&
        (product.isPresale ||
            product.isDirectSale ||
            product.isAlternativeChannels);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscribe();
  }

  @override
  void didUpdateWidget(ContactProducerButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.account != widget.account ||
        oldWidget.productId != widget.productId ||
        (oldWidget.product?.producerId == oldWidget.account) != _ownsProduct) {
      _subscribe();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_ownsProduct) {
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_changes?.cancel());
    super.dispose();
  }

  // Los eventos del chat invalidan la lectura actual de este producto.
  void _subscribe() {
    unawaited(_changes?.cancel());
    _verification++;
    _request = null;
    _opening = false;
    if (_ownsProduct) return;
    _changes = _repository
        .changes(widget.account)
        .listen(
          (_) => unawaited(_refresh()),
          onDone: () {
            if (!mounted) return;
            _verification++;
            setState(() {
              _request = null;
              _loading = false;
              _failed = true;
            });
          },
        );
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final verification = ++_verification;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final request = await _repository.readProductContact(
        account: widget.account,
        productId: widget.productId,
      );
      if (!mounted || verification != _verification) return;
      setState(() {
        _request = request;
        _failed =
            request != null &&
            request.isAccepted &&
            (request.id.isEmpty || (request.chatId?.isEmpty ?? true));
        _loading = false;
      });
    } catch (_) {
      if (!mounted || verification != _verification) return;
      setState(() {
        _request = null;
        _failed = true;
        _loading = false;
      });
    }
  }

  /// Vuelve a comprobar el estado antes de abrir el formulario de envío.
  Future<void> _openForm() async {
    if (_opening || _loading || _failed || _request != null || !_canSend) {
      return;
    }
    final account = widget.account;
    final productId = widget.productId;
    bool sameContext() =>
        widget.account == account && widget.productId == productId;
    setState(() => _opening = true);
    try {
      await _refresh();
      if (!mounted ||
          !sameContext() ||
          _loading ||
          _failed ||
          _request != null ||
          !_canSend) {
        return;
      }
      final product = widget.product!;
      await showModalBottomSheet<ContactRequest>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        builder: (_) => ContactRequestFormSheet(
          product: product,
          repository: _repository,
          account: account,
          closeOnDuplicate: true,
        ),
      );
      if (mounted && sameContext()) await _refresh();
    } finally {
      if (mounted && sameContext()) setState(() => _opening = false);
    }
  }

  Future<void> _openConversation(ContactRequest request) async {
    // El ID de solicitud enfoca el producto en la conversación compartida.
    await context.pushOnce<void>(
      Uri(
        pathSegments: [...AppRoutes.chatList.split('/'), request.chatId!],
        queryParameters: {'solicitud': request.id},
      ).toString(),
    );
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (_ownsProduct) return const SizedBox.shrink();
    final request = _request;
    final Widget action;
    if (_loading) {
      action = const Text('Verificando consulta…', textAlign: TextAlign.center);
    } else if (_failed) {
      action = TextButton(
        onPressed: _refresh,
        child: const Text('No se pudo verificar la consulta. Reintentar'),
      );
    } else if (request?.isPending == true) {
      action = const Text(
        'Consulta enviada · Esperando respuesta',
        textAlign: TextAlign.center,
      );
    } else if (request != null && request.isAccepted) {
      action = widget.secondary
          ? OutlinedButton.icon(
              onPressed: () => _openConversation(request),
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              label: const Text('Abrir conversación'),
            )
          : FilledButton.icon(
              onPressed: () => _openConversation(request),
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              label: const Text('Abrir conversación'),
            );
    } else if (_canSend) {
      action = OutlinedButton.icon(
        onPressed: _opening ? null : _openForm,
        icon: const Icon(Icons.question_answer_outlined),
        label: const Text('Consultar al productor'),
      );
    } else {
      return const SizedBox.shrink();
    }

    final content = SizedBox(width: double.infinity, child: action);
    if (!widget.asFooter) return content;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: SafeArea(top: false, child: content),
    );
  }
}
