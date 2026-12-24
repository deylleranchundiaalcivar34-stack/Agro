import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/widgets/agro_ui.dart';
import '../../data/repositories/product_search_history.dart';

/// Búsqueda existente con historial local opcional, separado por cuenta y contexto.
class ProductSearchField extends StatefulWidget {
  const ProductSearchField({
    super.key,
    required this.controller,
    required this.account,
    required this.onSubmitted,
    this.onChanged,
    this.scope = ProductSearchScope.catalogue,
    this.hint = 'Buscar por producto o categoría',
    this.history,
  });

  final TextEditingController controller;
  final String? account;
  final ValueChanged<String> onSubmitted;
  final ValueChanged<String>? onChanged;
  final ProductSearchScope scope;
  final String hint;
  final ProductSearchHistory? history;

  @override
  State<ProductSearchField> createState() => _ProductSearchFieldState();
}

class _ProductSearchFieldState extends State<ProductSearchField> {
  final _focus = FocusNode();
  List<String> _recent = [];
  bool _loading = false;
  bool _unavailable = false;
  int _request = 0;
  ProductSearchHistory get _history =>
      widget.history ?? ProductSearchHistory.instance;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
    widget.controller.addListener(_textChanged);
  }

  void _textChanged() {
    if (mounted) setState(() {});
  }

  void _focusChanged() {
    setState(() {});
    if (_focus.hasFocus) unawaited(_read());
  }

  Future<void> _read() =>
      _update((account, scope) => _history.load(account, scope));

  Future<void> _update(
    Future<List<String>> Function(String, ProductSearchScope) action,
  ) async {
    final request = ++_request;
    final account = widget.account;
    if (account == null || account.isEmpty) return;
    setState(() {
      _loading = true;
      _unavailable = false;
    });
    try {
      final items = await action(account, widget.scope);
      if (mounted && request == _request) setState(() => _recent = items);
    } catch (_) {
      if (mounted && request == _request) setState(() => _unavailable = true);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  void _submit(String term) {
    widget.controller.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    widget.onChanged?.call(term);
    final account = widget.account;
    if (account != null && account.isNotEmpty && term.trim().isNotEmpty) {
      // La persistencia local nunca bloquea la búsqueda ni su navegación.
      unawaited(
        _history
            .remember(account, widget.scope, term)
            .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
    }
    _focus.unfocus();
    widget.onSubmitted(term);
  }

  @override
  void didUpdateWidget(covariant ProductSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_textChanged);
      widget.controller.addListener(_textChanged);
    }
    if (oldWidget.account != widget.account ||
        oldWidget.scope != widget.scope) {
      if (oldWidget.account != widget.account) widget.controller.clear();
      ++_request;
      _recent = [];
      _loading = false;
      _unavailable = false;
      if (_focus.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_read());
        });
      }
    }
  }

  @override
  void dispose() {
    ++_request;
    widget.controller.removeListener(_textChanged);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: widget.controller,
          focusNode: _focus,
          onChanged: widget.onChanged,
          onSubmitted: _submit,
          textInputAction: TextInputAction.search,
          onTapOutside: (_) => _focus.unfocus(),
          decoration: AgroUi.search(
            widget.hint,
            action: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.controller.text.isNotEmpty)
                  IconButton(
                    tooltip: 'Limpiar búsqueda',
                    onPressed: () {
                      widget.controller.clear();
                      widget.onChanged?.call('');
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
                IconButton(
                  tooltip: 'Buscar productos',
                  onPressed: () => _submit(widget.controller.text),
                  icon: const Icon(Icons.arrow_forward_rounded),
                ),
              ],
            ),
          ),
        ),
        if (_focus.hasFocus &&
            widget.account != null &&
            widget.account!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AgroUi.spaceSm),
            child: AgroPanel(
              padding: const EdgeInsets.symmetric(
                horizontal: AgroUi.gap,
                vertical: AgroUi.spaceXs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AgroUi.spaceSm,
                    children: [
                      const Text('Búsquedas recientes'),
                      if (_recent.isNotEmpty)
                        TextButton(
                          onPressed: _loading
                              ? null
                              : () => _update(_history.clear),
                          child: const Text('Borrar todo'),
                        ),
                      IconButton(
                        tooltip: 'Cerrar recientes',
                        onPressed: _focus.unfocus,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  if (_loading)
                    const Text('Consultando historial…')
                  else if (_unavailable)
                    const Text(
                      'Historial no disponible. Puedes seguir buscando.',
                    )
                  else if (_recent.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: AgroUi.spaceSm),
                      child: Text('Tus búsquedas confirmadas aparecerán aquí.'),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 192),
                      child: ListView.builder(
                        shrinkWrap: true,
                        primary: false,
                        itemCount: _recent.length,
                        itemBuilder: (_, index) {
                          final term = _recent[index];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.history_rounded,
                              size: AgroUi.iconSmall,
                            ),
                            title: Text(
                              term,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => _submit(term),
                            trailing: IconButton(
                              tooltip: 'Eliminar búsqueda $term',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => _update(
                                (account, scope) =>
                                    _history.remove(account, scope, term),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
