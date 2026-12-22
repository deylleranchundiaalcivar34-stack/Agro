import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_statistics.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_report_encoder.dart';
import 'package:proyecto_agro/features/producer_reports/data/producer_report.dart';
import 'package:proyecto_agro/features/producer_reports/data/producer_reports_service.dart';
import 'package:proyecto_agro/features/producer_reports/presentation/producer_reports_viewmodel.dart';

import 'fixtures/producer_report_fixture.dart';

void main() {
  final range = AdminReportRange(DateTime(2026, 12, 1), DateTime(2026, 12, 7));
  test('período de Ecuador incluye hoy y respeta cambio de día UTC', () {
    final r = AdminReportRange.recent(7, now: DateTime.utc(2026, 12, 8, 4, 59));
    expect(r.label, '2026-12-01 a 2026-12-07');
    expect(r.days, 7);
    expect(
      AdminReportRange.recent(7, now: DateTime.utc(2026, 12, 8, 5)).end,
      DateTime.utc(2026, 12, 8),
    );
  });
  test(
    'stock físico conserva reservado; nulo no se transforma en cero ni agotado',
    () {
      final data = ProducerReport.fromMap(reportFixture());
      expect(data.products.first.physical, 4);
      expect(data.products.first.available, 2.5);
      expect(data.products[1].available, isNull);
      expect(data.products[1].exhausted, isFalse);
      expect(data.metric('solicitudes'), 5);
      expect(data.metric('entregados'), 1);
      expect(data.metric('valor_confirmado_usd'), 12.5);
      final invalid = reportFixture();
      (invalid['productos'] as List).first['fisico'] = 1;
      expect(() => ProducerReport.fromMap(invalid), throwsFormatException);
    },
  );
  test(
    'métricas no finitas y respuestas incompletas no crean cifras ficticias',
    () {
      for (final value in [double.nan, double.infinity, -1, null, 1.5]) {
        final map = reportFixture();
        map['totales']['solicitudes'] = value;
        expect(() => ProducerReport.fromMap(map), throwsFormatException);
      }
      final empty = ProducerReport.fromMap(reportFixture(empty: true));
      expect(empty.products, isEmpty);
      expect(empty.metric('solicitudes'), 0);
    },
  );
  test(
    'CSV preserva período/umbral/nulos y neutraliza fórmulas; no suma unidades',
    () {
      final map = reportFixture();
      map['productos'][0]['nombre'] = '=HYPERLINK("privado")';
      map['comprador'] = 'NO_EXPORTAR';
      final data = ProducerReport.fromMap(map);
      final report = data.export();
      final csv = utf8.decode(
        AdminReportEncoder.encode(
          report,
          range,
          DateTime.utc(2026, 12, 8),
          AdminReportFormat.csv,
        ),
      );
      expect(csv, contains('2026-12-01 a 2026-12-07'));
      expect(csv, contains('20%'));
      expect(csv, contains('Sin verificar'));
      expect(csv, contains("'=HYPERLINK"));
      expect(csv, isNot(contains('NO_EXPORTAR')));
      expect(report.totals!.skip(1).every((v) => v == ''), isTrue);
      final xlsx = AdminReportEncoder.encode(
        report,
        range,
        DateTime.utc(2026, 12, 8),
        AdminReportFormat.xlsx,
      );
      expect(xlsx.take(2), [80, 75]);
    },
  );
  test(
    'RPC solo recibe filtros, valida titular y conserva sin habilitar SQL',
    () async {
      String? account = reportOwner;
      var calls = 0;
      final service = ProducerReportsService.withTransport(
        account: () => account,
        read: (params) async {
          calls++;
          expect(params, {
            'p_inicio': '2026-12-01',
            'p_fin': '2026-12-07',
            'p_umbral': 20,
          });
          return reportFixture();
        },
        analyze: (_) async => {},
      );
      await service.read(reportOwner, range, 20);
      expect(calls, 1);
      account = otherReportOwner;
      await expectLater(
        service.read(reportOwner, range, 20),
        throwsA(ProducerReportsFailure.forbidden),
      );
      expect(calls, 1);
      account = reportOwner;
      await expectLater(
        service.read(reportOwner, range, 1),
        throwsFormatException,
      );
      expect(calls, 1);
    },
  );
  test('cambio de cuenta durante lectura descarta toda la respuesta', () async {
    String? account = reportOwner;
    final pending = Completer<Map<String, dynamic>>();
    final service = ProducerReportsService.withTransport(
      account: () => account,
      read: (_) => pending.future,
      analyze: (_) async => {},
    );
    final result = service.read(reportOwner, range, 20);
    account = otherReportOwner;
    pending.complete(reportFixture());
    await expectLater(result, throwsA(ProducerReportsFailure.forbidden));
  });
  test(
    'contrato ausente se distingue de error de conexión y no muestra ceros',
    () async {
      final service = ProducerReportsService.withTransport(
        account: () => reportOwner,
        read: (_) async => throw const PostgrestException(
          message: 'missing',
          code: 'PGRST202',
        ),
        analyze: (_) async => {},
      );
      final model = ProducerReportsViewModel(
        service,
        reportOwner,
        range: range,
      );
      addTearDown(model.dispose);
      await model.load();
      expect(model.error, ProducerReportsFailure.unavailable);
      expect(model.data, isNull);
    },
  );
  test('respuesta de otro productor o período no se acepta', () async {
    for (final field in ['productor', 'fin']) {
      final service = ProducerReportsService.withTransport(
        account: () => reportOwner,
        read: (_) async => reportFixture()
          ..[field] = field == 'productor' ? otherReportOwner : '2026-12-08',
        analyze: (_) async => {},
      );
      await expectLater(
        service.read(reportOwner, range, 20),
        throwsA(ProducerReportsFailure.forbidden),
      );
    }
  });
  test(
    'cambio rápido de filtros no recupera datos viejos ni orientación anterior',
    () async {
      final first = Completer<Map<String, dynamic>>(),
          second = Completer<Map<String, dynamic>>();
      var calls = 0;
      final service = ProducerReportsService.withTransport(
        account: () => reportOwner,
        read: (_) => ++calls == 1 ? first.future : second.future,
        analyze: (_) async => {},
      );
      final model = ProducerReportsViewModel(
        service,
        reportOwner,
        range: range,
      );
      addTearDown(model.dispose);
      final a = model.load();
      final b = model.load(lowStock: 30);
      second.complete(reportFixture(threshold: 30));
      await b;
      first.complete(reportFixture());
      await a;
      expect(model.data!.threshold, 30);
      expect(model.recommendations, isNull);
    },
  );
  test('IA voluntaria solo envía filtros, no registros; invalida al cambiar período', () async {
    var calls = 0;
    final pending = Completer<Map<String, dynamic>>();
    final service = ProducerReportsService.withTransport(
      account: () => reportOwner,
      read: (p) async => reportFixture(threshold: p['p_umbral']),
      analyze: (body) {
        calls++;
        expect(body, {
          'operation': 'producer_analytics',
          'role': 'producer',
          'start': '2026-12-01',
          'end': '2026-12-07',
          'threshold': 20,
        });
        return pending.future;
      },
    );
    final model = ProducerReportsViewModel(service, reportOwner, range: range);
    addTearDown(model.dispose);
    await model.load();
    expect(calls, 0);
    final a = model.analyze();
    await model.load(lowStock: 30);
    pending.complete({
      'context': {'inicio': '2026-12-01', 'fin': '2026-12-07', 'umbral': 20},
      'recommendations': ['antigua'],
    });
    await a;
    expect(model.recommendations, isNull);
    expect(model.data!.threshold, 30);
    expect(model.analyzing, isFalse);
  });
}
