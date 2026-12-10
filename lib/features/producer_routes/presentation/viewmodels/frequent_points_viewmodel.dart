import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../data/models/frequent_point.dart';
import '../../data/repositories/frequent_points_repository.dart';

class FrequentPointsViewModel extends ChangeNotifier {
  FrequentPointsViewModel(this._repository);

  final FrequentPointsRepository _repository;
  List<FrequentPoint> _points = const [];
  bool _loading = true;
  bool _writing = false;
  bool _disposed = false;
  String? _loadError;
  bool metadataReady = false;
  Future<void> checkMetadata() async {
    metadataReady = await _repository.supportsDetails();
    _notify();
  }

  List<FrequentPoint> get points => _points;
  bool get loading => _loading;
  bool get writing => _writing;
  String? get loadError => _loadError;

  Future<void> load() async {
    _loading = true;
    _loadError = null;
    _notify();
    try {
      _points = List.unmodifiable(await _repository.listMine());
    } catch (_) {
      _loadError = 'No se pudieron cargar los puntos frecuentes.';
    } finally {
      _loading = false;
      _notify();
    }
  }

  Future<bool> save({
    String? id,
    required String name,
    required LatLng coordinates,
    FrequentPointDetails? details,
  }) async {
    if (_writing) return false;
    _writing = true;
    _notify();
    try {
      final saved = await _repository.save(
        id: id,
        name: name,
        coordinates: coordinates,
        details: details,
      );
      final points = [..._points.where((point) => point.id != saved.id), saved]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _points = List.unmodifiable(points);
      return true;
    } catch (_) {
      return false;
    } finally {
      _writing = false;
      _notify();
    }
  }

  Future<String?> remove(String id) async {
    if (_writing) return null;
    _writing = true;
    _notify();
    try {
      await _repository.remove(id);
      _points = List.unmodifiable(_points.where((point) => point.id != id));
      return null;
    } on FrequentPointInUse {
      return 'Este punto se usa en un recorrido y no se puede eliminar.';
    } catch (_) {
      return 'No se pudo eliminar el punto. Intenta de nuevo.';
    } finally {
      _writing = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
