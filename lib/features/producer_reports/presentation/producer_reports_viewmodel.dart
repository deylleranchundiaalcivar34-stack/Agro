import 'package:flutter/foundation.dart';

import '../../admin/data/models/admin_statistics.dart';
import '../data/producer_report.dart';
import '../data/producer_reports_service.dart';

class ProducerReportsViewModel extends ChangeNotifier {
  ProducerReportsViewModel(this.service, this.owner, {AdminReportRange? range})
    : range = range ?? AdminReportRange.recent(30);
  final ProducerReportsService service;
  final String owner;
  AdminReportRange range;
  int? selectedDays = 30;
  int threshold = 20;
  ProducerReport? data;
  Object? error, aiError;
  bool loading = false, analyzing = false, _disposed = false;
  List<String>? recommendations;
  int _request = 0;

  Future<void> load({
    AdminReportRange? period,
    int? days,
    int? lowStock,
  }) async {
    final request = ++_request;
    if (period != null) {
      range = period;
      selectedDays = days;
    }
    if (lowStock != null) threshold = lowStock;
    data = null;
    error = null;
    recommendations = null;
    aiError = null;
    analyzing = false;
    loading = true;
    notifyListeners();
    try {
      final result = await service.read(owner, range, threshold);
      if (_disposed || request != _request) return;
      data = result;
    } catch (e) {
      if (!_disposed && request == _request) error = e;
    } finally {
      if (!_disposed && request == _request) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> analyze() async {
    if (analyzing || data == null || loading || _disposed) return;
    final request = _request;
    final report = data!;
    analyzing = true;
    aiError = null;
    recommendations = null;
    notifyListeners();
    try {
      final result = await service.analyze(report);
      if (!_disposed && request == _request) recommendations = result;
    } catch (e) {
      if (!_disposed && request == _request) aiError = e;
    } finally {
      if (!_disposed && request == _request) {
        analyzing = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _request++;
    data = null;
    recommendations = null;
    super.dispose();
  }
}
