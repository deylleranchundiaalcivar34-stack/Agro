import 'package:flutter/material.dart';

import 'osm_tile_provider.dart';
import 'map_attribution.dart';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/constants/app_colors.dart';

class MapPointPicker extends StatelessWidget {
  const MapPointPicker({
    super.key,
    required this.controller,
    required this.initialCenter,
    required this.initialZoom,
    required this.onMapReady,
    required this.onSelect,
    this.selectedPoint,
    this.showTiles = true,
    this.readOnly = false,
  });

  final MapController controller;
  final LatLng initialCenter;
  final double initialZoom;
  final VoidCallback onMapReady;
  final ValueChanged<LatLng> onSelect;
  final LatLng? selectedPoint;
  final bool showTiles;
  final bool readOnly;

  void _zoom(double delta) {
    final camera = controller.camera;
    controller.move(camera.center, (camera.zoom + delta).clamp(6.0, 18.0));
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        children: [
          Positioned.fill(
            child: FlutterMap(
              mapController: controller,
              options: MapOptions(
                initialCenter: initialCenter,
                initialZoom: initialZoom,
                minZoom: 6,
                maxZoom: 18,
                onMapReady: onMapReady,
                onTap: readOnly ? null : (_, point) => onSelect(point),
              ),
              children: [
                if (showTiles)
                  TileLayer(
                    tileProvider: OsmTileProvider(),
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.agroplus.app',
                    tileDisplay: const TileDisplay.instantaneous(),
                  ),
                if (selectedPoint case final point?)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: point,
                        width: 48,
                        height: 48,
                        child: const Icon(
                          Icons.place,
                          color: AppColors.primary,
                          size: 40,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const Positioned(bottom: 8, left: 8, child: MapAttribution()),
          Positioned(
            bottom: 48,
            right: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _zoomButton('Acercar mapa', Icons.add, 1),
                const SizedBox(height: 8),
                _zoomButton('Alejar mapa', Icons.remove, -1),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _zoomButton(String label, IconData icon, double delta) => Material(
    color: AppColors.surface,
    shape: const CircleBorder(),
    elevation: 2,
    child: IconButton(
      tooltip: label,
      onPressed: () => _zoom(delta),
      icon: Icon(icon),
      color: AppColors.primary,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    ),
  );
}
