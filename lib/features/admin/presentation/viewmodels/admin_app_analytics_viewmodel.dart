import 'package:flutter/foundation.dart';

import '../../data/models/admin_app_analytics.dart';
import '../../data/services/admin_app_analytics_service.dart';

class AdminAppAnalyticsViewModel extends ChangeNotifier {
  AdminAppAnalyticsViewModel(this._service);
  final AdminAppAnalyticsService _service;

  AdminAppAnalyticsPeriod _period = AdminAppAnalyticsPeriod.days30;
  AdminAppAnalyticsResult? _result;
  AdminAppAnalyticsFailure? _failure;
  bool _loading = false;
  bool _disposed = false;
  int _request = 0;

  AdminAppAnalyticsPeriod get period => _period;
  AdminAppAnalyticsResult? get result => _result;
  AdminAppAnalyticsFailure? get failure => _failure;
  bool get loading => _loading;

  Future<void> load({
    AdminAppAnalyticsPeriod? period,
    bool refresh = false,
  }) async {
    final selected = period ?? _period;
    if (_disposed || (_loading && selected == _period)) return;

    final request = ++_request;
    _period = selected;
    _loading = true;
    _failure = null;
    _result = null;
    notifyListeners();

    try {
      final data = await _service.load(selected, refresh: refresh);
      if (_disposed || request != _request) return;
      _result = data;
    } on AdminAppAnalyticsFailure catch (failure) {
      if (_disposed) return;
      if (failure == AdminAppAnalyticsFailure.forbidden) {
        _request++;
        _result = null;
        _failure = failure;
        _loading = false;
        notifyListeners();
        return;
      }
      if (request != _request) return;
      _failure = failure;
    } catch (_) {
      if (_disposed || request != _request) return;
      _failure = AdminAppAnalyticsFailure.queryError;
    }

    if (_disposed || request != _request) return;
    _loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _service.close();
    super.dispose();
  }
}
