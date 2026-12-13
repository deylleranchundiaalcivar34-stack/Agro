import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/osm_tile_provider.dart';

void main() {
  test('teselas públicas reutilizan caché, URL e identificación de AGRO+', () {
    final provider = OsmTileProvider();
    final layer = TileLayer(
      tileProvider: provider,
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    );
    final first = provider.getImage(
      const TileCoordinates(2, 3, 4),
      layer,
    ) as CachedNetworkImageProvider;
    final other = OsmTileProvider().getImage(
      const TileCoordinates(2, 3, 4),
      layer,
    );
    expect(first.url, 'https://tile.openstreetmap.org/4/2/3.png');
    expect(first, other);
    expect(first.headers?['User-Agent'], contains('AGRO+'));
    expect(first.headers?['Cache-Control'], isNull);
    expect(first.maxHeight, isNull);
    expect(first.maxWidth, isNull);
  });
}
