import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/product_phase.dart';

typedef CatalogueFilters = ({
  String? category,
  ProductPhase? phase,
  bool? visibility,
});

/// Selecciones en borrador: únicamente Navigator.pop confirma los criterios.
class CatalogueFilterSheet extends StatefulWidget {
  const CatalogueFilterSheet({
    super.key,
    required this.initial,
    required this.categories,
    this.categoriesOnly = false,
    this.mine = false,
    this.visible = 0,
    this.hidden = 0,
    this.categoryError,
  });

  final CatalogueFilters initial;
  final List<String> categories;
  final bool categoriesOnly;
  final bool mine;
  final int visible, hidden;
  final String? categoryError;

  @override
  State<CatalogueFilterSheet> createState() => _CatalogueFilterSheetState();
}

class _CatalogueFilterSheetState extends State<CatalogueFilterSheet> {
  late String? _category = widget.initial.category;
  late ProductPhase? _phase = widget.initial.phase;
  late bool? _visibility = widget.initial.visibility;

  Widget _option(
    String label,
    bool selected,
    VoidCallback select, {
    Key? key,
  }) => ListTile(
    key: key,
    contentPadding: EdgeInsets.zero,
    selected: selected,
    title: Text(label),
    trailing: Icon(
      selected
          ? Icons.radio_button_checked_rounded
          : Icons.radio_button_off_rounded,
      color: selected ? AppColors.primary : AppColors.textSecondary,
      size: AgroUi.iconSmall,
    ),
    onTap: select,
  );

  List<Widget> get _categories => [
    _option(
      'Todas las categorías',
      _category == null,
      () => setState(() => _category = null),
    ),
    for (final category in widget.categories)
      _option(
        category,
        _category == category,
        () => setState(() => _category = category),
      ),
    if (widget.categoryError != null) Text(widget.categoryError!),
    if (widget.categories.isEmpty && widget.categoryError == null)
      const Text(
        'No hay categorías cargadas. Actualiza el catálogo para consultarlas.',
      ),
  ];

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AgroUi.inset,
        0,
        AgroUi.inset,
        AgroUi.inset,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.categoriesOnly ? 'Categorías' : 'Filtros',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Cancelar filtros',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const Divider(),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.categoriesOnly)
                      ..._categories
                    else ...[
                      Text(
                        'Fase comercial',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      _option(
                        'Todas las fases',
                        _phase == null,
                        () => setState(() => _phase = null),
                      ),
                      for (final phase in ProductPhase.values)
                        if (widget.mine || phase != ProductPhase.organic)
                          _option(
                            phase.label,
                            _phase == phase,
                            () => setState(() => _phase = phase),
                          ),
                      const Divider(),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Categoría'),
                        subtitle: Text(_category ?? 'Todas las categorías'),
                        children: _categories,
                      ),
                      if (widget.mine) ...[
                        const SizedBox(height: AgroUi.spaceSm),
                        Text(
                          'Visibilidad',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        _option(
                          'Todos ${widget.visible + widget.hidden}',
                          _visibility == null,
                          () => setState(() => _visibility = null),
                          key: const ValueKey('visibility-Todos'),
                        ),
                        _option(
                          'Visibles ${widget.visible}',
                          _visibility == true,
                          () => setState(() => _visibility = true),
                          key: const ValueKey('visibility-Visibles'),
                        ),
                        _option(
                          'Ocultos ${widget.hidden}',
                          _visibility == false,
                          () => setState(() => _visibility = false),
                          key: const ValueKey('visibility-Ocultos'),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AgroUi.spaceSm),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AgroUi.spaceSm,
              runSpacing: AgroUi.spaceSm,
              children: [
                OutlinedButton(
                  onPressed: () => setState(() {
                    _category = null;
                    if (!widget.categoriesOnly) {
                      _phase = null;
                      _visibility = null;
                    }
                  }),
                  child: const Text('Limpiar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop<CatalogueFilters>(context, (
                    category: _category,
                    phase: _phase,
                    visibility: _visibility,
                  )),
                  child: const Text('Mostrar resultados'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
