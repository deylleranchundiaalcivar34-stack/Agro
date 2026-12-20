import 'package:flutter/material.dart';

import '../behavior/agro_scroll_behavior.dart';
import '../constants/app_colors.dart';
import '../constants/app_durations.dart';
import 'agro_ui.dart';

class AgroSelectOption<T> {
  const AgroSelectOption(this.value, this.label);

  final T? value;
  final String label;
}

class AgroSelectField<T> extends FormField<T> {
  AgroSelectField({
    super.key,
    super.initialValue,
    required this.decoration,
    required this.options,
    required this.onChanged,
    this.hint,
    this.readOnly = false,
    super.validator,
  }) : super(
         enabled: onChanged != null && options.isNotEmpty,
         builder: (field) => (field as _AgroSelectFieldState<T>)._buildField(),
       );

  final InputDecoration decoration;
  final List<AgroSelectOption<T>> options;
  final ValueChanged<T?>? onChanged;
  final String? hint;
  final bool readOnly;

  @override
  FormFieldState<T> createState() => _AgroSelectFieldState<T>();
}

class _AgroSelectFieldState<T> extends FormFieldState<T> {
  bool _focused = false;

  @override
  AgroSelectField<T> get widget => super.widget as AgroSelectField<T>;

  @override
  void didUpdateWidget(AgroSelectField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialValue != oldWidget.initialValue) {
      setValue(widget.initialValue);
    }
  }

  @override
  void reset() {
    super.reset();
    widget.onChanged?.call(value);
  }

  Future<void> _open() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showModalBottomSheet<AgroSelectOption<T>>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      sheetAnimationStyle: AnimationStyle(
        duration: AppDurations.resolve(
          context,
          const Duration(milliseconds: 200),
        ),
        reverseDuration: AppDurations.resolve(
          context,
          const Duration(milliseconds: 150),
        ),
      ),
      builder: (_) => _OptionsSheet(
        title: widget.decoration.labelText ?? 'Seleccionar opción',
        options: widget.options,
        selected: value,
      ),
    );
    if (!mounted || picked == null || !widget.enabled) return;
    if (!widget.options.any((option) => option.value == picked.value)) return;
    didChange(picked.value);
    widget.onChanged?.call(picked.value);
  }

  Widget _buildField() {
    final selected = widget.options
        .where((option) => option.value == value)
        .firstOrNull;
    final label = selected?.label ?? widget.hint ?? widget.decoration.hintText;
    final theme = Theme.of(context);
    return Semantics(
      button: !widget.readOnly,
      readOnly: widget.readOnly,
      enabled: widget.enabled,
      child: InkWell(
        onTap: widget.enabled ? _open : null,
        onFocusChange: (focused) => setState(() => _focused = focused),
        borderRadius: AgroUi.corners,
        child: InputDecorator(
          isEmpty: label == null,
          isFocused: _focused && widget.enabled,
          decoration: widget.decoration.copyWith(
            enabled: widget.enabled || widget.readOnly,
            filled: true,
            fillColor: widget.readOnly
                ? AppColors.surfaceVariant
                : widget.decoration.fillColor,
            errorText: errorText,
            suffixIcon: widget.readOnly
                ? const Icon(
                    Icons.lock_outline,
                    size: 18,
                    color: AppColors.textSecondary,
                  )
                : const Icon(Icons.expand_more_rounded),
          ),
          child: Text(
            label ?? '',
            softWrap: true,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: !widget.enabled && !widget.readOnly
                  ? theme.disabledColor
                  : selected == null
                  ? AppColors.textSecondary
                  : AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionsSheet<T> extends StatefulWidget {
  const _OptionsSheet({
    required this.title,
    required this.options,
    required this.selected,
  });

  final String title;
  final List<AgroSelectOption<T>> options;
  final T? selected;

  @override
  State<_OptionsSheet<T>> createState() => _OptionsSheetState<T>();
}

class _OptionsSheetState<T> extends State<_OptionsSheet<T>> {
  String _query = '';

  String _searchText(String text) => text
      .trim()
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll(RegExp('[úü]'), 'u')
      .replaceAll('ñ', 'n');

  @override
  Widget build(BuildContext context) {
    final searchable = widget.options.length > 8;
    final options = _query.isEmpty
        ? widget.options
        : widget.options
              .where((option) => _searchText(option.label).contains(_query))
              .toList();
    final height = MediaQuery.sizeOf(context).height * .72;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: searchable ? height : 0,
            maxHeight: height,
          ),
          child: ScrollConfiguration(
            behavior: const AgroScrollBehavior(),
            child: ListView.separated(
              shrinkWrap: !searchable,
              padding: const EdgeInsets.fromLTRB(
                AgroUi.inset,
                0,
                AgroUi.inset,
                12,
              ),
              itemCount: options.isEmpty ? 2 : options.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.title,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Cerrar opciones',
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      if (searchable)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: TextField(
                            decoration: AgroUi.search('Buscar opción'),
                            onChanged: (text) =>
                                setState(() => _query = _searchText(text)),
                            textInputAction: TextInputAction.search,
                          ),
                        ),
                    ],
                  );
                }
                if (options.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(AgroUi.inset),
                    child: Text('No encontramos opciones.'),
                  );
                }
                final option = options[index - 1];
                final selected = option.value == widget.selected;
                return ListTile(
                  selected: selected,
                  minTileHeight: 48,
                  tileColor: AppColors.background,
                  selectedTileColor: AppColors.primarySurface,
                  selectedColor: AppColors.primaryDark,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  title: Text(option.label),
                  trailing: selected
                      ? const Icon(
                          Icons.check_rounded,
                          color: AppColors.primaryDark,
                        )
                      : null,
                  onTap: () => Navigator.pop(context, option),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
