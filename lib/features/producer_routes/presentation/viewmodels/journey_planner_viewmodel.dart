import '../../data/models/journey_calculation.dart';
import '../../data/repositories/journey_route_repository.dart';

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
    departure = draft?.departure;
    calculation = draft?.calculation;
  }
  DateTime? departure;
  JourneyCalculation? calculation;
  bool calculating = false;
  int _revision = 0;
  void _invalidate() {
    _revision++;
    calculation = null;
    error = null;
  }

  void setDeparture(DateTime? value) {
    departure = value;
    notifyListeners();
  }

  int get visitSeconds =>
      _stops.skip(1).fold(0, (s, p) => s + p.visitMinutes * 60);
  int? get totalSeconds => calculation == null
      ? null
      : calculation!.route.durationSeconds.round() + visitSeconds;
  DateTime? arrivalAt(int index) {
    if (departure == null || calculation == null) return null;
    var seconds = 0.0;
    for (var i = 0; i < index; i++) {
      if (i > 0) seconds += _stops[i].visitMinutes * 60;
      seconds += calculation!.legs[i].durationSeconds;
    }
    return departure!.add(Duration(milliseconds: (seconds * 1000).round()));
  }

  Future<void> calculate(JourneyRouteRepository repository) async {
    if (calculating || calculation != null || _stops.length < 2 || saving) {
      return;
    }
    final revision = _revision;
    calculating = true;
    error = null;
    notifyListeners();
    try {
      final result = await repository.calculate(
        _stops.map((s) => s.point).toList(),
      );
      if (!_disposed && revision == _revision) calculation = result;
    } catch (e) {
      if (!_disposed && revision == _revision) {
        error = e
            .toString()
            .replaceFirst('Bad state: ', '')
            .replaceFirst('FormatException: ', '');
      }
    } finally {
      calculating = false;
      if (!_disposed) notifyListeners();
    }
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
    if (calculating) return null;
    saving = true;
    error = null;
    notifyListeners();
    final draft = JourneyDraft(
      id: _id,
      departure: departure,
      calculation: calculation,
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
    _invalidate();
    _stops.add(stop);
    notifyListeners();
    return true;
  }

  void edit(int index, JourneyStop stop) {
    _invalidate();
    _stops[index] = stop;
    notifyListeners();
  }

  void remove(int index) {
    _invalidate();
    _stops.removeAt(index);
    notifyListeners();
  }

  void reorder(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex--;
    if (oldIndex == newIndex) return;
    _invalidate();
    final item = _stops.removeAt(oldIndex);
    _stops.insert(newIndex, item);
    notifyListeners();
  }

  void move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _stops.length) return;
    _invalidate();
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
  JourneyDraft snapshot() => JourneyDraft(
    title: title.trim(),
    stops: List.unmodifiable(_stops),
    departure: departure,
    calculation: calculation,
  );
}
