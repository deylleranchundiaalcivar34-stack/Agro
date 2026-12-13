import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// Reutiliza la caché HTTP existente, sin descargar regiones ni guardar GPS.
class OsmTileProvider extends TileProvider {
  OsmTileProvider()
    : super(headers: {'User-Agent': 'AGRO+ (com.agro.app.proyecto_agro)'});

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      CachedNetworkImageProvider(
        getTileUrl(coordinates, options),
        headers: headers,
      );
}
