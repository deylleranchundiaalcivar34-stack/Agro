import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../../core/constants/app_colors.dart';
import 'osm_tile_provider.dart';

/// Raster existente, con una paleta sobria inspirada en Positron; no es vectorial.
class AgroMapTiles extends StatefulWidget {
  const AgroMapTiles({
    super.key,
    this.tileProvider,
    this.tileBuilder,
    this.onTileError,
    this.showStatus = true,
  });
  static const url = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  final TileProvider? tileProvider;
  final TileBuilder? tileBuilder;
  final VoidCallback? onTileError;
  final bool showStatus;
  @override
  State<AgroMapTiles> createState() => _AgroMapTilesState();
}

class _AgroMapTilesState extends State<AgroMapTiles> {
  late final _provider = OsmTileProvider();
  final _images = <TileCoordinates, TileImage>{};
  Timer? _timeout;
  int _attempt = 0;
  bool _loading = true, _failed = false, _scheduled = false;
  @override
  void initState() {
    super.initState();
    _deadline();
  }

  void _deadline() {
    _timeout?.cancel();
    if (widget.showStatus)
      _timeout = Timer(const Duration(seconds: 12), () {
        if (mounted && _loading)
          setState(() {
            _loading = false;
            _failed = true;
          });
      });
  }

  void _record(TileImage image, int attempt) {
    if (!widget.showStatus || attempt != _attempt) return;
    _images[image.coordinates] = image;
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final failed = _images.values.any((i) => i.loadError);
      final ready = _images.values.any((i) => i.readyToDisplay);
      if (!failed && !ready) return;
      _timeout?.cancel();
      if (_loading || _failed != failed)
        setState(() {
          _loading = false;
          _failed = failed;
        });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _retry() {
    setState(() {
      _attempt++;
      _images.clear();
      _loading = true;
      _failed = false;
    });
    _deadline();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _provider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final attempt = _attempt;
    return Stack(
      children: [
        TileLayer(
          key: ValueKey(attempt),
          urlTemplate: AgroMapTiles.url,
          userAgentPackageName: 'com.agro.app.proyecto_agro',
          tileProvider: widget.tileProvider ?? _provider,
          tileDisplay: const TileDisplay.instantaneous(),
          evictErrorTileStrategy: EvictErrorTileStrategy.dispose,
          errorTileCallback: (image, _, _) {
            _record(image, attempt);
            widget.onTileError?.call();
          },
          tileBuilder: (context, child, image) => AgroMapTile(
            image: image,
            decorate: widget.tileBuilder,
            onChange: () => _record(image, attempt),
            onRemove: () {
              if (identical(_images[image.coordinates], image))
                _images.remove(image.coordinates);
            },
          ),
        ),
        if (widget.showStatus && (_loading || _failed))
          Positioned(
            top: 8,
            left: 8,
            right: 8,
            child: Align(
              alignment: Alignment.topLeft,
              child: Material(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _failed
                              ? 'Mapa base no disponible. Revisa la conexión.'
                              : 'Cargando mapa base…',
                        ),
                      ),
                      if (_failed)
                        IconButton(
                          tooltip: 'Reintentar mapa base',
                          onPressed: _retry,
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// TileImage compara por coordenadas. La suscripción debe comparar por identidad.
class AgroMapTile extends StatefulWidget {
  const AgroMapTile({
    super.key,
    required this.image,
    this.decorate,
    this.onChange,
    this.onRemove,
  });
  final TileImage image;
  final TileBuilder? decorate;
  final VoidCallback? onChange;
  final VoidCallback? onRemove;
  @override
  State<AgroMapTile> createState() => _AgroMapTileState();
}

class _AgroMapTileState extends State<AgroMapTile> {
  @override
  void initState() {
    super.initState();
    widget.image.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant AgroMapTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.image, widget.image)) {
      oldWidget.image.removeListener(_changed);
      oldWidget.onRemove?.call();
      widget.image.addListener(_changed);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.image.removeListener(_changed);
    widget.onRemove?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.onChange?.call();
    final child = ColorFiltered(
      // Reduce el ruido cromático solo en la base; marcadores y rutas conservan sus colores.
      colorFilter: const ColorFilter.matrix([
        .370,
        .572,
        .058,
        0,
        12,
        .170,
        .772,
        .058,
        0,
        12,
        .170,
        .572,
        .258,
        0,
        12,
        0,
        0,
        0,
        1,
        0,
      ]),
      child: RawImage(image: widget.image.imageInfo?.image, fit: BoxFit.fill),
    );
    return widget.decorate?.call(context, child, widget.image) ?? child;
  }
}
