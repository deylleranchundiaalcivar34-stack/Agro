enum AdminAppAnalyticsPeriod {
  days7(7),
  days30(30),
  days90(90);

  const AdminAppAnalyticsPeriod(this.days);
  final int days;
}

class AdminAppAnalyticsReport {
  const AdminAppAnalyticsReport({
    required this.start,
    required this.end,
    required this.fetchedAt,
    required this.hasData,
    required this.totals,
    required this.screens,
    required this.events,
  });

  factory AdminAppAnalyticsReport.fromJson(Object? value) {
    final json = _object(value);
    final start = _date(json['start']);
    final end = _date(json['end']);
    final fetchedAt = json['fetchedAt'] is String
        ? DateTime.tryParse(json['fetchedAt'] as String)
        : null;
    final hasData = json['hasData'];

    if (start.isAfter(end) ||
        fetchedAt == null ||
        !fetchedAt.isUtc ||
        hasData is! bool) {
      throw const FormatException('Invalid Analytics report metadata.');
    }
    return AdminAppAnalyticsReport(
      start: start,
      end: end,
      fetchedAt: fetchedAt,
      hasData: hasData,
      totals: AdminAppAnalyticsTotals.fromJson(json['totals']),
      screens: _counts(json['screens']),
      events: _counts(json['events']),
    );
  }

  final DateTime start;
  final DateTime end;
  final DateTime fetchedAt;
  final bool hasData;
  final AdminAppAnalyticsTotals totals;
  final List<AdminAppAnalyticsCount> screens;
  final List<AdminAppAnalyticsCount> events;

  static DateTime _date(Object? value) {
    if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      throw const FormatException('Invalid Analytics report date.');
    }
    final result = DateTime.tryParse('${value}T00:00:00Z');
    if (result == null || !result.toIso8601String().startsWith('${value}T')) {
      throw const FormatException('Invalid Analytics report date.');
    }
    return result;
  }

  static List<AdminAppAnalyticsCount> _counts(Object? value) {
    if (value is! List) {
      throw const FormatException('Invalid Analytics breakdown.');
    }
    return List.unmodifiable(value.map(AdminAppAnalyticsCount.fromJson));
  }
}

class AdminAppAnalyticsTotals {
  const AdminAppAnalyticsTotals({
    required this.activeUsers,
    required this.sessions,
    required this.screenViews,
    required this.engagementSeconds,
    required this.eventCount,
  });

  factory AdminAppAnalyticsTotals.fromJson(Object? value) {
    final json = _object(value);
    final seconds = json['engagementSeconds'];
    if (seconds is! num || !seconds.isFinite || seconds < 0) {
      throw const FormatException('Invalid Analytics engagement total.');
    }
    return AdminAppAnalyticsTotals(
      activeUsers: _count(json['activeUsers']),
      sessions: _count(json['sessions']),
      screenViews: _count(json['screenViews']),
      engagementSeconds: seconds.toDouble(),
      eventCount: _count(json['eventCount']),
    );
  }

  final int activeUsers;
  final int sessions;
  final int screenViews;
  final double engagementSeconds;

  double? get meanEngagementSeconds =>
      activeUsers == 0 ? null : engagementSeconds / activeUsers;
  final int eventCount;
}

class AdminAppAnalyticsCount {
  const AdminAppAnalyticsCount(this.name, this.count);

  factory AdminAppAnalyticsCount.fromJson(Object? value) {
    final json = _object(value);
    final name = json['name'];
    if (name is! String || name.trim().isEmpty) {
      throw const FormatException('Invalid Analytics label.');
    }
    return AdminAppAnalyticsCount(name.trim(), _count(json['count']));
  }

  final String name;
  final int count;
}

Map<Object?, Object?> _object(Object? value) {
  if (value is! Map) throw const FormatException('Invalid Analytics object.');
  return value;
}

int _count(Object? value) {
  if (value is! int || value < 0) {
    throw const FormatException('Invalid Analytics count.');
  }
  return value;
}
