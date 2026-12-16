import '../../../../core/network/marketplace_revision.dart';

import 'package:flutter/foundation.dart';

import '../../data/models/producer_map_entry.dart';
import '../../data/repositories/public_location_repository.dart';
import '../../../products/data/repositories/products_repository.dart';

/// Conserva el último resultado y comparte cargas concurrentes del mismo módulo.
class MapProducersViewModel extends ChangeNotifier {
  MapProducersViewModel({
    required this.locations,
    required this.products,
    this.timeout = const Duration(seconds: 12),
  });
  final PublicLocationRepository locations;
  final ProductsRepository products;
  final Duration timeout;
  List<ProducerMapEntry> entries = const [];
  bool loading = true;
  bool hasLoaded = false;
  String? error;
  Future<void>? _pending;
  DateTime? _loadedAt;
  int _revision = MarketplaceRevision.value;
  bool _disposed = false;
  Duration? lastLoadDuration;
  int lastQueryCount = 0;
  Future<void> load({bool force = false}) {
    if (_disposed) return Future.value();
    if (_pending != null) return _pending!;
    if (hasLoaded &&
        !force &&
        _revision == MarketplaceRevision.value &&
        _loadedAt != null &&
        DateTime.now().difference(_loadedAt!) < const Duration(seconds: 30)) {
      return Future.value();
    }
    return _pending = _fetch().whenComplete(() => _pending = null);
  }

  Future<void> _fetch() async {
    loading = true;
    error = null;
    lastQueryCount = 0;
    notifyListeners();
    final watch = Stopwatch()..start();
    var active = true;
    final revision = MarketplaceRevision.value;
    var queryCount = 0;
    try {
      final next = await (() async {
        queryCount++;
        final zones = await locations.listPublished();
        if (zones.isEmpty || _disposed || !active) {
          return const <ProducerMapEntry>[];
        }
        queryCount++;
        final rows = await products.getPublishedProductsForProducers(
          zones.map((zone) => zone.producerId),
        );
        return ProducerMapEntry.fromData(zones, rows);
      })().timeout(timeout);
      if (_disposed) return;
      if (revision != MarketplaceRevision.value) {
        _loadedAt = null;
        return;
      }
      _loadedAt = DateTime.now();
      _revision = revision;
      entries = List.unmodifiable(next);
      hasLoaded = true;
    } on Object {
      if (_disposed) return;
      error = 'No se pudieron actualizar los productores.';
    } finally {
      active = false;
      if (!_disposed) {
        loading = false;
        lastLoadDuration = watch.elapsed;
        lastQueryCount = queryCount;
        assert(() {
          debugPrint(
            '[Mapa] productores: ${watch.elapsedMilliseconds} ms; consultas lógicas: $lastQueryCount',
          );
          return true;
        }());
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
