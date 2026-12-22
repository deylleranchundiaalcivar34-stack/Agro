import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/models/profile_notification.dart';
import '../../data/repositories/profile_notifications_repository.dart';
import '../../../products/presentation/viewmodels/phase_viewmodel.dart';

/// Shares the account inbox and read status between the bell and the list.
class ProfileNotificationsViewModel extends ChangeNotifier {
  ProfileNotificationsViewModel(this._repository, {this.phases}) {
    phases?.addListener(_phaseChanged);
  }
  final PhaseViewModel? phases;
  void _phaseChanged() {
    if (!_disposed) notifyListeners();
  }

  PhaseViewModel? get _mine =>
      _userId != null && phases?.owns(_userId!) == true ? phases : null;

  final ProfileNotificationsRepository _repository;
  StreamSubscription<List<ProfileNotification>>? _subscription;
  Completer<void>? _firstResult;
  Timer? _initialTimeout;
  String? _userId;
  int _subscriptionVersion = 0;
  int _accountVersion = 0;
  bool _disposed = false;
  final _confirmedRead = <String>{};
  final _marking = <String>{};

  List<ProfileNotification> _notifications = const [];
  // Los avisos privados sustituyen a su espejo de Realtime.
  List<ProfileNotification> get notifications {
    final mine = _mine;
    final privateReady =
        mine != null &&
        mine.inboxReady &&
        !mine.unavailable &&
        mine.error == null;
    final merged = <String, ProfileNotification>{};
    for (final row in [
      ..._notifications.where(
        (r) => r.referenceType != 'propuesta_fase' || !privateReady,
      ),
      ...?mine?.alerts,
    ]) {
      final key =
          row.referenceType == 'propuesta_fase' && row.referenceId != null
          ? 'fase:${row.referenceId}'
          : row.id;
      merged[key] = row;
    }
    return _newestFirst(merged.values.toList().reversed.toList());
  }

  int get unreadCount => notifications.where((item) => !item.isRead).length;
  bool owns(String? account) => account != null && _userId == account;
  String? get account => _userId;
  bool get isLoading => _firstResult != null;
  String? _error;
  String? get error => _error;

  void setAccount(String? userId) {
    if (_userId == userId) return;
    _cancelSubscription();
    _accountVersion++;
    _userId = userId;
    _confirmedRead.clear();
    _marking.clear();
    markingAll = false;
    _notifications = const [];
    _error = null;
    if (userId == null) {
      notifyListeners();
    } else {
      unawaited(refresh());
    }
  }

  Future<void> refresh() async {
    final userId = _userId;
    if (userId == null) return;
    if (_firstResult case final pending?) return pending.future;
    unawaited(_mine?.refresh());
    _cancelSubscription();
    final version = _subscriptionVersion;
    final firstResult = Completer<void>();
    _firstResult = firstResult;
    _error = null;
    notifyListeners();

    void failed() {
      if (version != _subscriptionVersion) return;
      _error = 'No pudimos actualizar tus notificaciones.';
      _finishFirstResult();
      notifyListeners();
    }

    _initialTimeout = Timer(const Duration(seconds: 12), failed);
    try {
      _subscription = _repository
          .watchMine(userId)
          .listen(
            (rows) {
              if (version != _subscriptionVersion) return;
              if (rows.any((r) => r.referenceType == 'propuesta_fase')) {
                unawaited(_mine?.refresh());
              }
              _notifications = List.unmodifiable(_newestFirst(rows));
              _error = null;
              _finishFirstResult();
              notifyListeners();
            },
            onError: (Object _) => failed(),
            onDone: () {
              if (_firstResult != null) failed();
            },
          );
    } catch (_) {
      failed();
    }
    return firstResult.future;
  }

  List<ProfileNotification> _newestFirst(List<ProfileNotification> rows) {
    final dated = <ProfileNotification>[];
    final undated = <ProfileNotification>[];
    for (final row in rows.reversed) {
      final item = _confirmedRead.contains(row.id) ? row.asRead() : row;
      (item.createdAt == null ? undated : dated).add(item);
    }
    dated.sort((a, b) {
      final byDate = b.createdAt!.compareTo(a.createdAt!);
      return byDate == 0 ? b.id.compareTo(a.id) : byDate;
    });
    return [
      ...dated,
      ...undated.where((item) => !item.isRead),
      ...undated.where((item) => item.isRead),
    ];
  }

  bool isMarking(String id) => _marking.contains(id);

  Future<bool> markAsRead(String id) async {
    final userId = _userId;
    if (userId == null || !_marking.add(id)) return false;
    final account = _accountVersion;
    notifyListeners();
    try {
      final mine = _mine;
      if (mine != null && mine.alerts.any((a) => a.id == id)) {
        if (!await mine.markAlertRead(id)) return false;
      } else {
        await _repository.markAsRead(userId, id);
      }
      if (_disposed || account != _accountVersion) return false;
      _confirmedRead.add(id);
      _notifications = List.unmodifiable(
        _notifications.map((item) => item.id == id ? item.asRead() : item),
      );
      return true;
    } finally {
      if (!_disposed && account == _accountVersion) {
        _marking.remove(id);
        notifyListeners();
      }
    }
  }

  bool markingAll = false;
  Future<void> markAllAsRead() async {
    if (markingAll || isLoading) return;
    final account = _accountVersion;
    markingAll = true;
    notifyListeners();
    try {
      final pending = notifications
          .where((item) => !item.isRead)
          .map((item) => item.id)
          .toList();
      for (final id in pending) {
        if (_disposed || account != _accountVersion) return;
        await markAsRead(id);
      }
    } finally {
      if (!_disposed && account == _accountVersion) {
        markingAll = false;
        notifyListeners();
      }
    }
  }

  void _finishFirstResult() {
    _initialTimeout?.cancel();
    _firstResult?.complete();
    _firstResult = null;
  }

  void _cancelSubscription() {
    _subscriptionVersion++;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _finishFirstResult();
  }

  @override
  void dispose() {
    phases?.removeListener(_phaseChanged);
    _disposed = true;
    _cancelSubscription();
    super.dispose();
  }
}
