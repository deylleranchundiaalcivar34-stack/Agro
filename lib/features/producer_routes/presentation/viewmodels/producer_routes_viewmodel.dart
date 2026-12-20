import 'package:flutter/foundation.dart';

import '../../data/models/producer_journey.dart';
import '../../data/repositories/producer_journeys_repository.dart';

class ProducerRoutesViewModel extends ChangeNotifier {
  ProducerRoutesViewModel(this.repository);
  final ProducerJourneysRepository repository;
  List<ProducerJourney> journeys = [];
  final List<JourneyDraft> drafts = [];
  bool loading = true, _disposed = false;
  String? error;
  Future<void>? _pending;
  Future<void> load() =>
      _pending ??= _load().whenComplete(() => _pending = null);
  Future<void> _load() async {
    loading = true;
    error = null;
    _notify();
    try {
      final rows = await repository.listMine().timeout(
        const Duration(seconds: 12),
      );
      if (!_disposed) journeys = rows;
    } catch (_) {
      if (!_disposed) error = 'No se pudieron cargar tus recorridos.';
    } finally {
      loading = false;
      _notify();
    }
  }

  ProducerJourney? get next {
    final candidates =
        journeys
            .where(
              (j) =>
                  j.status == 'publicado' &&
                  (j.departure?.isAfter(DateTime.now()) ?? false),
            )
            .toList()
          ..sort((a, b) => a.departure!.compareTo(b.departure!));
    return candidates.firstOrNull;
  }

  void keep(JourneyDraft draft, {int? index}) {
    if (index == null) {
      drafts.add(draft);
    } else {
      drafts[index] = draft;
    }
    _notify();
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
