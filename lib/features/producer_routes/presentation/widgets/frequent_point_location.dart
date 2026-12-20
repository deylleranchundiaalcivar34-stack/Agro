import '../../../../core/constants/app_colors.dart';
import 'journey_design.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../data/models/frequent_point.dart';
import '../../../map/data/models/ecuador_administrative_catalog.dart';
import '../../../map/presentation/widgets/map_point_picker.dart';
import '../../../profile/presentation/widgets/profile_subpage.dart';

const placeTypes = {
  'tienda': 'Tienda',
  'mercado': 'Mercado',
  'finca': 'Finca',
  'cliente': 'Cliente',
  'otro': 'Otro',
};
IconData placeIcon(String type) => switch (type) {
  'tienda' => Icons.storefront_outlined,
  'mercado' => Icons.shopping_basket_outlined,
  'finca' => Icons.agriculture_outlined,
  'cliente' => Icons.person_outline,
  _ => Icons.place_outlined,
};
String pointArea(FrequentPoint point, List<EcuadorProvince> catalog) {
  for (final p in catalog) {
    if (p.code == point.details.provinceCode) {
      final canton = p.cantons
          .where((c) => c.code == point.details.cantonCode)
          .firstOrNull;
      return [if (canton != null) canton.name, p.name].join(', ');
    }
  }
  return 'Ubicación guardada';
}

class FrequentPointLocation extends StatefulWidget {
  const FrequentPointLocation({
    super.key,
    required this.point,
    required this.showTiles,
    this.allowEditing = false,
  });
  final FrequentPoint point;
  final bool showTiles;
  final bool allowEditing;
  @override
  State<FrequentPointLocation> createState() => _FrequentPointLocationState();
}

class _FrequentPointLocationState extends State<FrequentPointLocation> {
  final _map = MapController();
  List<EcuadorProvince> _catalog = [];
  bool _ready = false;
  @override
  void initState() {
    super.initState();
    EcuadorAdministrativeCatalog.load()
        .then((rows) {
          if (mounted) setState(() => _catalog = rows);
        })
        .catchError((Object _) {});
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => ProfileSubpage(
    title: 'Ubicación guardada',
    actions: [
      if (widget.allowEditing)
        IconButton(
          tooltip: 'Editar punto',
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => Navigator.pop(context, true),
        ),
    ],
    child: LayoutBuilder(
      builder: (context, bounds) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: MapPointPicker(
                      controller: _map,
                      initialCenter: widget.point.coordinates,
                      initialZoom: 15,
                      onMapReady: () {
                        if (mounted) setState(() => _ready = true);
                      },
                      onSelect: (_) {},
                      selectedPoint: widget.point.coordinates,
                      showTiles: widget.showTiles,
                      readOnly: true,
                    ),
                  ),
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Material(
                      color: AppColors.surface,
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: 'Centrar punto guardado',
                        icon: const Icon(Icons.center_focus_strong),
                        onPressed: _ready
                            ? () => _map.move(widget.point.coordinates, 15)
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: bounds.maxHeight * .38),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.point.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(placeTypes[widget.point.details.type] ?? 'Otro'),
                        if (widget.point.details.visitMinutes > 0)
                          Text(
                            '${widget.point.details.visitMinutes} min de visita',
                          ),
                      ],
                    ),
                    if (pointArea(widget.point, _catalog) !=
                        'Ubicación guardada')
                      Text(pointArea(widget.point, _catalog)),
                    if (widget.point.details.reference case final reference?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(reference),
                      ),
                    const SizedBox(height: 8),
                    Text(
                      'Consulta de un lugar privado. El marcador no se modifica.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
