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
    required this.onCategorySelected,
  });

  final TextEditingController controller;
  final ProductNameSearch search;
  final bool enabled;
  final ValueChanged<int> onCategorySelected;

  @override
  State<ProductNameField> createState() => _ProductNameFieldState();
}

class _ProductNameFieldState extends State<ProductNameField> {
  final _focusNode = FocusNode();
  String? _optionsQuery;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<Iterable<ProductNameSuggestion>> _search(
    TextEditingValue value,
  ) async {
    final query = ProductNameSuggestion.normalizeQuery(value.text);
    final options = await widget.search(query);
    if (!mounted || _currentQuery != query) return const [];
    _optionsQuery = query;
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
      onSelected: (option) => widget.onCategorySelected(option.category.id),
      fieldViewBuilder: (context, controller, focusNode, submit) =>
          TextFormField(
            controller: controller,
            focusNode: focusNode,
            enabled: widget.enabled,
            textCapitalization: TextCapitalization.words,
            onFieldSubmitted: (_) {
              if (_optionsQuery == _currentQuery) submit();
            },
            decoration: const InputDecoration(
              labelText: 'Nombre del producto',
              helperText: 'Obligatorio',
              hintText: 'Ej. Aguacate Hass',
              prefixIcon: Icon(Icons.eco_outlined),
            ),
            validator: (value) => value == null || value.trim().length < 3
                ? 'Escribe un nombre de al menos 3 caracteres.'
                : null,
          ),
      optionsViewBuilder: (context, select, options) {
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
