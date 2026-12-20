import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/product_name_suggestion.dart';

class ProductNameField extends StatefulWidget {
  const ProductNameField({
    super.key,
    required this.controller,
    required this.search,
    required this.enabled,
    required this.onCategoryResolved,
    required this.onSearchingChanged,
    required this.onNameChanged,
    this.onSuggestionSelected,
    this.readOnly = false,
  });

  final TextEditingController controller;
  final ProductNameSearch search;
  final bool enabled;
  final bool readOnly;
  final ValueChanged<int> onCategoryResolved;
  final ValueChanged<bool> onSearchingChanged;
  final VoidCallback onNameChanged;
  final VoidCallback? onSuggestionSelected;

  @override
  State<ProductNameField> createState() => _ProductNameFieldState();
}

class _ProductNameFieldState extends State<ProductNameField> {
  final _focusNode = FocusNode();
  String? _optionsQuery;
  int _requestId = 0;
  bool _searching = false;
  String _helper = 'Obligatorio';

  void _setSearching(bool searching) {
    setState(() => _searching = searching);
    widget.onSearchingChanged(searching);
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<Iterable<ProductNameSuggestion>> _search(
    TextEditingValue value,
  ) async {
    if (widget.readOnly) return const [];
    final query = ProductNameSuggestion.normalizeQuery(value.text);
    final requestId = ++_requestId;
    _setSearching(query.length >= 3);
    List<ProductNameSuggestion> options;
    var failed = false;
    try {
      options = await widget.search(query);
    } on Exception {
      options = const [];
      failed = true;
    }
    if (!mounted || requestId != _requestId || _currentQuery != query) {
      return const [];
    }
    _optionsQuery = query;
    _helper = query.length < 3
        ? 'Obligatorio'
        : failed
        ? 'Sin conexión al catálogo. Puedes registrar el producto manualmente.'
        : options.isEmpty
        ? 'Sin coincidencias. Puedes registrar el producto manualmente.'
        : 'Selecciona una sugerencia para usar su categoría.';
    _setSearching(false);
    final exact = options
        .where(
          (option) =>
              ProductNameSuggestion.normalizeQuery(option.name) == query,
        )
        .toList();
    if (exact.length == 1) {
      widget.onCategoryResolved(exact.single.category.id);
    }
    return options;
  }

  String get _currentQuery =>
      ProductNameSuggestion.normalizeQuery(widget.controller.text);

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<ProductNameSuggestion>(
      textEditingController: widget.controller,
      focusNode: _focusNode,
      optionsViewOpenDirection: OptionsViewOpenDirection.mostSpace,
      displayStringForOption: (option) => option.name,
      optionsBuilder: _search,
      onSelected: (option) {
        ++_requestId;
        _optionsQuery = _currentQuery;
        _helper = 'Producto del catálogo agrícola';
        _setSearching(false);
        widget.onCategoryResolved(option.category.id);
        widget.onSuggestionSelected?.call();
        _focusNode.unfocus();
      },
      fieldViewBuilder: (context, controller, focusNode, submit) =>
          TextFormField(
            controller: controller,
            focusNode: focusNode,
            enabled: widget.enabled,
            readOnly: widget.readOnly,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => widget.onNameChanged(),
            onFieldSubmitted: (_) {
              if (_optionsQuery == _currentQuery) submit();
            },
            decoration: InputDecoration(
              labelText: 'Nombre del producto',
              filled: widget.readOnly,
              fillColor: AppColors.surfaceVariant,
              helperText: widget.readOnly
                  ? 'Producto confirmado · usa Corregir para cambiarlo'
                  : _searching
                  ? 'Buscando en el catálogo agrícola…'
                  : _helper,
              helperMaxLines: 2,
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          semanticsLabel: 'Buscando producto',
                        ),
                      ),
                    )
                  : widget.readOnly
                  ? const Icon(Icons.lock_outline, size: 18)
                  : null,
              hintText: 'Ej. Aguacate Hass',
              prefixIcon: const Icon(Icons.eco_outlined),
            ),
            validator: (value) => value == null || value.trim().length < 3
                ? 'Escribe un nombre de al menos 3 caracteres.'
                : null,
          ),
      optionsViewBuilder: (context, select, options) {
        if (widget.readOnly) return const SizedBox.shrink();
        final highlighted = AutocompleteHighlightedOption.of(context);
        final displayedQuery = _optionsQuery;
        return ValueListenableBuilder(
          valueListenable: widget.controller,
          builder: (context, value, child) =>
              displayedQuery == ProductNameSuggestion.normalizeQuery(value.text)
              ? child!
              : const SizedBox.shrink(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Material(
              color: AppColors.surface,
              elevation: 3,
              shape: const RoundedRectangleBorder(
                borderRadius: AgroUi.corners,
                side: BorderSide(color: AppColors.divider),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                primary: false,
                children: [
                  for (final (index, option) in options.indexed)
                    ListTile(
                      title: Text(option.name),
                      subtitle: Text(option.category.name),
                      selected: index == highlighted,
                      selectedTileColor: AppColors.primarySurface,
                      onTap: () {
                        if (displayedQuery == _currentQuery) select(option);
                      },
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
