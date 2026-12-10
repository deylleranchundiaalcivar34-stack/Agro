import 'package:flutter/foundation.dart';

import '../../data/models/producer_journey.dart';

/// Borrador de sesión. No calcula rutas ni publica ubicaciones.
class JourneyPlannerViewModel extends ChangeNotifier {
  JourneyPlannerViewModel({JourneyDraft? draft}) {
    title = draft?.title ?? '';
    _stops = List.of(draft?.stops ?? const []);
  }
  static const maxStops = 12;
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
