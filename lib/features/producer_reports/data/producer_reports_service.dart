import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/supabase_service.dart';
import '../../admin/data/models/admin_statistics.dart';
import '../../assistant/data/assistant_service.dart' show AssistantTransport;
import 'producer_report.dart';

enum ProducerReportsFailure { unavailable, forbidden, connection, quota }

typedef ProducerReportRead = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> params,
);

class ProducerReportsService {
  ProducerReportsService(SupabaseService service)
    : this.withTransport(
        account: () => service.currentUser?.id,
        read: (params) async => Map<String, dynamic>.from(
          await service.client.rpc('agro_reportes_productor', params: params)
              as Map,
        ),
        analyze: (body) async {
          final response = await service.client.functions.invoke(
            'agro-assistant',
            body: body,
          );
          if (response.status != 200) {
            throw switch (response.status) {
              401 || 403 => ProducerReportsFailure.forbidden,
              429 => ProducerReportsFailure.quota,
              _ => ProducerReportsFailure.unavailable,
            };
          }
          return Map<String, dynamic>.from(response.data as Map);
        },
      );

  ProducerReportsService.withTransport({
    required this.account,
    required ProducerReportRead read,
    required AssistantTransport analyze,
  }) : _read = read,
       _analyze = analyze;
  final String? Function() account;
  final ProducerReportRead _read;
  final AssistantTransport _analyze;

  void requireOwner(String owner) {
    if (owner.isEmpty || account() != owner) {
      throw ProducerReportsFailure.forbidden;
    }
  }

  Future<ProducerReport> read(
    String owner,
    AdminReportRange range,
    int threshold,
  ) async {
    requireOwner(owner);
    if (range.days < 1 || range.days > 366 || threshold < 5 || threshold > 50) {
      throw const FormatException('Filtro inválido.');
    }
    try {
      final map = await _read({
        'p_inicio': AdminReportRange.isoDate(range.start),
        'p_fin': AdminReportRange.isoDate(range.end),
        'p_umbral': threshold,
      }).timeout(const Duration(seconds: 20));
      requireOwner(owner);
      final report = ProducerReport.fromMap(map);
      if (report.owner != owner ||
          report.range.label != range.label ||
          report.threshold != threshold) {
        throw ProducerReportsFailure.forbidden;
      }
      return report;
    } on PostgrestException catch (e) {
      requireOwner(owner);
      throw switch (e.code) {
        'PGRST202' || '42883' => ProducerReportsFailure.unavailable,
        '42501' => ProducerReportsFailure.forbidden,
        _ => ProducerReportsFailure.connection,
      };
    }
  }

  Future<List<String>> analyze(ProducerReport report) async {
    requireOwner(report.owner);
    try {
      // El cliente NO envía métricas: el servidor vuelve a consultar con el JWT.
      final response = await _analyze({
        'operation': 'producer_analytics',
        'role': 'producer',
        'start': AdminReportRange.isoDate(report.range.start),
        'end': AdminReportRange.isoDate(report.range.end),
        'threshold': report.threshold,
      }).timeout(const Duration(seconds: 40));
      requireOwner(report.owner);
      if (response['context'] is! Map ||
          response['context']['inicio'] !=
              AdminReportRange.isoDate(report.range.start) ||
          response['context']['fin'] !=
              AdminReportRange.isoDate(report.range.end) ||
          response['context']['umbral'] != report.threshold) {
        throw const FormatException('Orientación de otro período.');
      }
      return List<String>.from(response['recommendations'] as List);
    } on FunctionException catch (e) {
      requireOwner(report.owner);
      throw switch (e.status) {
        401 || 403 => ProducerReportsFailure.forbidden,
        429 => ProducerReportsFailure.quota,
        _ => ProducerReportsFailure.unavailable,
      };
    }
  }
}
