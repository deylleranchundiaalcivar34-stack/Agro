import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../data/models/producer_journey.dart';
import '../../data/repositories/producer_journeys_repository.dart';

/// Borrador privado con guardado atómico cuando el servidor lo admite.
class JourneyPlannerViewModel extends ChangeNotifier {
  JourneyPlannerViewModel({JourneyDraft? draft})
    : _id = draft?.id ?? const Uuid().v4() {
    title = draft?.title ?? '';
    _stops = List.of(draft?.stops ?? const []);
  }
  static const maxStops = 12;
  final String _id;
  bool persistent = false, saving = false, _disposed = false;
  String? error;
  Future<void> checkPersistence(ProducerJourneysRepository repository) async {
    final available = await repository.supportsDrafts();
    if (_disposed) return;
    persistent = available;
    notifyListeners();
  }

  Future<JourneyDraft?> save(ProducerJourneysRepository repository) async {
    if (!persistent || saving || title.trim().isEmpty) return null;
    saving = true;
    error = null;
    notifyListeners();
    final draft = JourneyDraft(
      id: _id,
      title: title.trim(),
      stops: List.unmodifiable(_stops),
    );
    try {
      await repository.saveDraft(draft);
      return draft;
    } catch (_) {
      error = 'No se confirmó el guardado. Puedes reintentar sin duplicar el borrador.';
      return null;
    } finally {
      saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  String title = '';
  List<JourneyStop> _stops = [];
  List<JourneyStop> get stops => List.unmodifiable(_stops);
  bool get canAdd => _stops.length < maxStops;
  bool get canKeep => title.trim().isNotEmpty && _stops.length >= 2;
  bool add(JourneyStop stop) {
    if (!canAdd) return false;
    _stops.add(stop);
    notifyListeners();
    return true;
  }

  void edit(int index, JourneyStop stop) {
    _stops[index] = stop;
    notifyListeners();
  }

  void remove(int index) {
    _stops.removeAt(index);
    notifyListeners();
  }

  void reorder(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex--;
    if (oldIndex == newIndex) return;
    final item = _stops.removeAt(oldIndex);
    _stops.insert(newIndex, item);
    notifyListeners();
  }

  void move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _stops.length) return;
    final item = _stops.removeAt(index);
    _stops.insert(target, item);
    notifyListeners();
  }

  String label(int index) => String.fromCharCode(65 + index);
  String role(int index) => index == 0
      ? 'Origen'
      : index == _stops.length - 1
      ? 'Destino'
      : 'Parada';
  JourneyDraft snapshot() =>
      JourneyDraft(title: title.trim(), stops: List.unmodifiable(_stops));
}
