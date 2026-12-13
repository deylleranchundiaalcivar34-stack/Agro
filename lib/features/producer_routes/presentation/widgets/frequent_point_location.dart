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
  });
  final FrequentPoint point;
  final bool showTiles;
  @override
  State<FrequentPointLocation> createState() => _FrequentPointLocationState();
}

class _FrequentPointLocationState extends State<FrequentPointLocation> {
  final _map = MapController();
  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      JourneyDesign(builder: _buildJourneyContent);

  Widget _buildJourneyContent(BuildContext context) => ProfileSubpage(
    title: widget.point.name,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          const Text('Lugar privado · puedes mover y ampliar el mapa.'),
          const SizedBox(height: 12),
          Expanded(
            child: MapPointPicker(
              controller: _map,
              initialCenter: widget.point.coordinates,
              initialZoom: 15,
              onMapReady: () {},
              onSelect: (_) {},
              selectedPoint: widget.point.coordinates,
              showTiles: widget.showTiles,
            ),
          ),
        ],
      ),
    ),
  );
}
