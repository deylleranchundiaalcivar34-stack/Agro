import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_service.dart';
import '../models/admin_app_analytics.dart';

enum AdminAppAnalyticsFailure {
  forbidden,
  notConfigured,
  connection,
  providerUnavailable,
  quotaExhausted,
  providerError,
  queryError;

  bool get allowsStaleData => switch (this) {
    connection ||
    providerUnavailable ||
    quotaExhausted ||
    providerError => true,
    _ => false,
  };

  static AdminAppAnalyticsFailure fromResponse(int status, Object? details) {
    final code = details is Map ? details['code'] : null;
    return switch ((status, code)) {
      (401 || 403, _) => forbidden,
      (404, _) || (503, 'not_configured') => notConfigured,
      (503, 'provider_unavailable') => providerUnavailable,
      (429, 'quota_exhausted') => quotaExhausted,
      (502, 'provider_error') => providerError,
      _ => queryError,
    };
  }
}

/// Sends one aggregate query with the active Supabase session.
class AdminAppAnalyticsApi {
  AdminAppAnalyticsApi(this._supabase);
  final SupabaseService _supabase;

  Future<AdminAppAnalyticsReport> fetch(AdminAppAnalyticsPeriod period) async {
    try {
      final response = await _supabase.client.functions
          .invoke(
            'admin-app-analytics',
            method: HttpMethod.post,
            body: {'days': period.days},
          )
          .timeout(const Duration(seconds: 12));
      return AdminAppAnalyticsReport.fromJson(response.data);
    } on TimeoutException {
      throw AdminAppAnalyticsFailure.connection;
    } on FunctionsFetchException {
      throw AdminAppAnalyticsFailure.connection;
    } on FunctionException catch (error) {
      throw AdminAppAnalyticsFailure.fromResponse(error.status, error.details);
    } on FormatException {
      throw AdminAppAnalyticsFailure.queryError;
    }
  }
}

typedef AdminAppAnalyticsResult = ({
  AdminAppAnalyticsReport report,
  AdminAppAnalyticsFailure? staleBecause,
});

/// Keeps one in-memory response per period while this admin session is active.
class AdminAppAnalyticsService {
  AdminAppAnalyticsService({
    required this._userId,
    required this._currentAdminId,
    required this._fetch,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final String _userId;
  final String? Function() _currentAdminId;
  final Future<AdminAppAnalyticsReport> Function(AdminAppAnalyticsPeriod)
  _fetch;
  final DateTime Function() _now;
  final _cache =
      <
        AdminAppAnalyticsPeriod,
        ({AdminAppAnalyticsReport report, DateTime receivedAt})
      >{};
  final _pending = <AdminAppAnalyticsPeriod, Future<AdminAppAnalyticsResult>>{};
  static const _freshFor = Duration(minutes: 5);
  static const _retainFor = Duration(hours: 24);
  int _revision = 0;
  bool _closed = false;

  Future<AdminAppAnalyticsResult> load(
    AdminAppAnalyticsPeriod period, {
    bool refresh = false,
  }) async {
    _checkSession(_revision);
    final pending = _pending[period];
    if (pending != null) return pending;

    final cached = _cache[period];
    if (!refresh && cached != null && _within(cached.receivedAt, _freshFor)) {
      return (report: cached.report, staleBecause: null);
    }
    late final Future<AdminAppAnalyticsResult> request;
    request = _load(period, _revision).whenComplete(() {
      if (identical(_pending[period], request)) _pending.remove(period);
    });
    _pending[period] = request;
    return request;
  }

  Future<AdminAppAnalyticsResult> _load(
    AdminAppAnalyticsPeriod period,
    int revision,
  ) async {
    try {
      final report = await _fetch(period);
      _checkSession(revision);
      _cache[period] = (report: report, receivedAt: _now());
      return (report: report, staleBecause: null);
    } on AdminAppAnalyticsFailure catch (failure) {
      _checkSession(revision);
      if (failure == AdminAppAnalyticsFailure.forbidden) _clear();
      if (failure == AdminAppAnalyticsFailure.notConfigured) _cache.clear();
      final saved = _cache[period];
      if (failure.allowsStaleData &&
          saved != null &&
          _within(saved.receivedAt, _retainFor)) {
        return (report: saved.report, staleBecause: failure);
      }
      rethrow;
    }
  }

  bool _within(DateTime receivedAt, Duration limit) {
    final age = _now().difference(receivedAt);
    return !age.isNegative && age < limit;
  }

  void _checkSession(int revision) {
    if (_closed || _currentAdminId() != _userId) {
      _clear();
      throw AdminAppAnalyticsFailure.forbidden;
    }
    if (_revision != revision) throw AdminAppAnalyticsFailure.forbidden;
  }

  void _clear() {
    _revision++;
    _cache.clear();
    _pending.clear();
  }

  void close() {
    _closed = true;
    _clear();
  }
}
