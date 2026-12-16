import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_select_field.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/ecuador_administrative_catalog.dart';

typedef MapFilters = ({
  String? province,
  String? canton,
  String? category,
  double radiusKm,
});

const MapFilters defaultMapFilters = (
  province: null,
  canton: null,
  category: null,
  radiusKm: 20,
);

class MapFiltersSheet extends StatefulWidget {
  const MapFiltersSheet({
    super.key,
    required this.initial,
    required this.provinces,
    required this.categories,
    required this.hasPosition,
    this.showDistance = true,
    required this.countResults,
  });

  final MapFilters initial;
  final Future<List<EcuadorProvince>> provinces;
  final List<String> categories;
  final bool hasPosition;
  final bool showDistance;
  final int Function(MapFilters) countResults;

  @override
  State<MapFiltersSheet> createState() => _MapFiltersSheetState();
}

class _MapFiltersSheetState extends State<MapFiltersSheet> {
  late String? _province = widget.initial.province;
  late String? _canton = widget.initial.canton;
  late String? _category = widget.initial.category;
  late double _radiusKm = widget.initial.radiusKm;

  MapFilters get _draft => (
    province: _province,
    canton: _canton,
    category: _category,
    radiusKm: _radiusKm,
  );

  void _clear() => setState(() {
    _province = null;
    _canton = null;
    _category = null;
    _radiusKm = defaultMapFilters.radiusKm;
  });

  Widget _areaDropdown({
    required String label,
    required String? selected,
    required String all,
    required Iterable<String> names,
    required ValueChanged<String?> onChanged,
  }) => AgroSelectField<String>(
    initialValue: selected,
    decoration: InputDecoration(
      labelText: label,
      filled: true,
      fillColor: AppColors.surface,
    ),
    options: [
      AgroSelectOption(null, all),
      for (final name in names) AgroSelectOption(name, name),
    ],
    onChanged: onChanged,
  );

  Widget _buildZone() => AgroPanel(
    color: AppColors.background,
    padding: const EdgeInsets.all(12),
    child: FutureBuilder<List<EcuadorProvince>>(
      future: widget.provinces,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text('No se pudo cargar el catálogo de provincias.');
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(),
          );
        }
        final provinces = snapshot.requireData;
        final province = provinces
            .where((area) => area.name == _province)
            .firstOrNull;
        return Column(
          children: [
            _areaDropdown(
              label: 'Provincia',
              selected: _province,
              all: 'Todas las provincias',
              names: provinces.map((area) => area.name),
              onChanged: (value) => setState(() {
                _province = value;
                _canton = null;
              }),
            ),
            if (province != null) ...[
              const SizedBox(height: 8),
              _areaDropdown(
                label: 'Cantón / ciudad',
                selected: _canton,
                all: 'Todos los cantones',
                names: province.cantons.map((area) => area.name),
                onChanged: (value) => setState(() => _canton = value),
              ),
            ],
          ],
        );
      },
    ),
  );

  Widget _buildCategories() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final category in <String?>[null, ...widget.categories])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: AgroChoiceChip(
              label: category ?? 'Todas',
              selected: _category == category,
              onTap: () => setState(
                () => _category = _category == category ? null : category,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _buildDistance(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return AgroPanel(
      color: AppColors.primarySurface,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.radar_outlined,
                color: AppColors.primaryDark,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Distancia máxima', style: theme.titleSmall),
              ),
              if (widget.hasPosition)
                AgroTag('${_radiusKm.round()} km', muted: true),
            ],
          ),
          if (widget.hasPosition)
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                tickMarkShape: SliderTickMarkShape.noTickMark,
              ),
              child: Slider(
                value: _radiusKm,
                min: 5,
                max: 100,
                divisions: 19,
                label: '${_radiusKm.round()} km',
                semanticFormatterCallback: (value) =>
                    '${value.round()} kilómetros',
                onChanged: (value) => setState(() => _radiusKm = value),
              ),
            )
          else
            const Padding(
              padding: EdgeInsets.only(top: 8, bottom: 4),
              child: Text(
                'Con tu ubicación activa puedes filtrar por distancia.',
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final count = widget.countResults(_draft);
    final buttonLabel = switch (count) {
      0 => 'Ver resultados',
      1 => 'Ver 1 productor',
      _ => 'Ver $count productores',
    };

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .83,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AgroUi.inset, 0, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Filtrar productores',
                    style: theme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar filtros',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AgroUi.inset,
                0,
                AgroUi.inset,
                16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Zona', style: theme.titleSmall),
                  const SizedBox(height: 8),
                  _buildZone(),
                  if (widget.categories.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Categoría', style: theme.titleSmall),
                    const SizedBox(height: 4),
                    _buildCategories(),
                  ],
                  const SizedBox(height: 12),
                  if (widget.showDistance) _buildDistance(context),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AgroUi.inset,
                vertical: 8,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (count == 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        'Sin coincidencias',
                        textAlign: TextAlign.end,
                        style: theme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      TextButton(
                        onPressed: _draft == defaultMapFilters ? null : _clear,
                        child: const Text('Limpiar'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.pop(context, _draft),
                          child: Text(buttonLabel, textAlign: TextAlign.center),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
