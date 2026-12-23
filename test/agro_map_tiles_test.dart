import 'dart:async';

import 'package:proyecto_agro/features/map/presentation/widgets/agro_map_tiles.dart';

import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
// Reproduce el ciclo de vida de Tile en la versión 7.0.2 instalada.
// ignore: implementation_imports
import 'package:flutter_map/src/layer/tile_layer/tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

class _Tiles extends TileProvider {
  final pending = <TileCoordinates, Completer<ImageInfo>>{};
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _Image(pending[coordinates] = Completer<ImageInfo>());
}

class _Image extends ImageProvider<_Image> {
  _Image(this.result);
  final Completer<ImageInfo> result;
  @override
  Future<_Image> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(_Image key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(result.future);
}

ImageInfo _image() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(Colors.green, BlendMode.src);
  final picture = recorder.endRecording();
  final result = ImageInfo(image: picture.toImageSync(1, 1));
  picture.dispose();
  return result;
}

void main() {
  testWidgets(
    'carga inicial sin gestos, plazo finito y reintento mantienen la cámara',
    (tester) async {
      final tiles = _Tiles();
      final controller = MapController();
      await tester.pumpWidget(
        MaterialApp(
          home: FlutterMap(
            mapController: controller,
            options: const MapOptions(
              initialCenter: LatLng(-1.67, -78.65),
              initialZoom: 8,
            ),
            children: [AgroMapTiles(tileProvider: tiles)],
          ),
        ),
      );
      final center = controller.camera.center, zoom = controller.camera.zoom;
      expect(find.text('Cargando mapa base…'), findsOneWidget);
      expect(tiles.pending, isNotEmpty);
      await tester.pump(const Duration(seconds: 13));
      expect(find.textContaining('Mapa base no disponible'), findsOneWidget);
      await tester.tap(find.byTooltip('Reintentar mapa base'));
      await tester.pump();
      for (final result in tiles.pending.values) {
        if (!result.isCompleted) result.complete(_image());
      }
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('Cargando mapa base…'), findsNothing);
      expect(find.textContaining('Mapa base no disponible'), findsNothing);
      expect(
        tester
            .widgetList<RawImage>(find.byType(RawImage))
            .any((i) => i.image != null),
        isTrue,
      );
      expect(controller.camera.center, center);
      expect(controller.camera.zoom, zoom);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets('error de proveedor se explica sin bloquear marcadores', (
    tester,
  ) async {
    final tiles = _Tiles();
    await tester.pumpWidget(
      MaterialApp(
        home: FlutterMap(
          options: const MapOptions(
            initialCenter: LatLng(0, 0),
            initialZoom: 8,
          ),
          children: [
            AgroMapTiles(tileProvider: tiles),
            MarkerLayer(
              markers: [
                Marker(
                  point: const LatLng(0, 0),
                  child: const Icon(Icons.place),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    for (final result in tiles.pending.values) {
      result.completeError(StateError('QA sin red'));
    }
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Mapa base no disponible'), findsOneWidget);
    expect(find.byIcon(Icons.place), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'una tesela sustituida en las mismas coordenadas se pinta sin gestos',
    (tester) async {
      final first = Completer<ImageInfo>(), second = Completer<ImageInfo>();
      TileImage tile(Completer<ImageInfo> result) => TileImage(
        vsync: const TestVSync(),
        coordinates: const TileCoordinates(1, 1, 3),
        imageProvider: _Image(result),
        onLoadComplete: (_) {},
        onLoadError: (_, _, _) {},
        tileDisplay: const TileDisplay.instantaneous(),
        errorImage: null,
        cancelLoading: Completer<void>(),
      );
      final a = tile(first), b = tile(second);
      Widget page(TileImage image) => MaterialApp(
        home: Stack(
          children: [
            Tile(
              key: const ValueKey('same-coordinate'),
              tileImage: image,
              tileBuilder: (_, _, image) => AgroMapTile(image: image),
              scaledTileSize: 256,
              currentPixelOrigin: const Point(0, 0),
            ),
          ],
        ),
      );
      a.load();
      await tester.pumpWidget(page(a));
      first.complete(_image());
      await tester.pump();
      await tester.pump();
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      b.load();
      await tester.pumpWidget(page(b));
      second.complete(_image());
      await tester.pump();
      await tester.pump();
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      await tester.pumpWidget(const SizedBox());
      a.dispose();
      b.dispose();
    },
  );
}
