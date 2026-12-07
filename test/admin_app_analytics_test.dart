import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_app_analytics.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_app_analytics_service.dart';
import 'package:proyecto_agro/features/admin/presentation/viewmodels/admin_app_analytics_viewmodel.dart';
import 'package:proyecto_agro/features/admin/presentation/widgets/admin_app_analytics_section.dart';

void main() {
  const period = AdminAppAnalyticsPeriod.days30;
  final report = AdminAppAnalyticsReport.fromJson(_payload());

  test('decodes the aggregate response and rejects a malformed response', () {
    expect(report.totals.engagementSeconds, 121.5);
    expect(report.totals.activeUsers, 12);
    expect(report.screens.first.name, 'catalogo');
    expect(
      () => AdminAppAnalyticsReport.fromJson({
        ..._payload(),
        'end': '2026-11-31',
      }),
      throwsFormatException,
    );
  });

  test('computes mean foreground time using active users only', () {
    expect(report.totals.meanEngagementSeconds, 10.125);
    const noUsers = AdminAppAnalyticsTotals(
      activeUsers: 0,
      sessions: 1,
      screenViews: 1,
      engagementSeconds: 120,
      eventCount: 3,
    );
    expect(noUsers.meanEngagementSeconds, isNull);
  });

  test('maps permission and provider codes without using remote messages', () {
    expect(
      AdminAppAnalyticsFailure.fromResponse(503, {'code': 'not_configured'}),
      AdminAppAnalyticsFailure.notConfigured,
    );
    expect(
      AdminAppAnalyticsFailure.fromResponse(503, {
        'code': 'provider_unavailable',
      }),
      AdminAppAnalyticsFailure.providerUnavailable,
    );
    expect(
      AdminAppAnalyticsFailure.fromResponse(503, {'message': 'not_configured'}),
      AdminAppAnalyticsFailure.queryError,
    );
    expect(
      AdminAppAnalyticsFailure.fromResponse(401, null),
      AdminAppAnalyticsFailure.forbidden,
    );
    expect(
      AdminAppAnalyticsFailure.fromResponse(404, null),
      AdminAppAnalyticsFailure.notConfigured,
    );
    expect(
      AdminAppAnalyticsFailure.fromResponse(429, {'code': 'quota_exhausted'}),
      AdminAppAnalyticsFailure.quotaExhausted,
    );
  });

  test(
    'shares the same period in flight and relies on its fresh cache',
    () async {
      final pending = Completer<AdminAppAnalyticsReport>();
      var requests = 0;
      final service = AdminAppAnalyticsService(
        userId: 'admin1',
        currentAdminId: () => 'admin1',
        fetch: (_) {
          requests++;
          return pending.future;
        },
      );
      final first = service.load(period);
      final second = service.load(period, refresh: true);
      expect(requests, 1);
      pending.complete(report);
      expect((await first).report, same(report));
      expect((await second).report, same(report));
      expect((await service.load(period)).staleBecause, isNull);
      expect(requests, 1);
    },
  );

  test(
    'expired cache backs up a provider failure, then clears on denial',
    () async {
      var now = DateTime.utc(2026, 12, 6, 16);
      AdminAppAnalyticsFailure? error;
      final service = AdminAppAnalyticsService(
        userId: 'admin1',
        currentAdminId: () => 'admin1',
        now: () => now,
        fetch: (_) async {
          if (error case final failure?) throw failure;
          return report;
        },
      );
      await service.load(period);
      now = now.add(const Duration(minutes: 6));
      error = AdminAppAnalyticsFailure.providerUnavailable;
      final fallback = await service.load(period);
      expect(fallback.report, same(report));
      expect(
        fallback.staleBecause,
        AdminAppAnalyticsFailure.providerUnavailable,
      );
      error = AdminAppAnalyticsFailure.forbidden;
      await expectLater(service.load(period, refresh: true), throwsA(error));
      error = AdminAppAnalyticsFailure.connection;
      await expectLater(service.load(period), throwsA(error));
    },
  );

  test(
    'rejects results after the session changes while the call is pending',
    () async {
      String? verified = 'admin1';
      final pending = Completer<AdminAppAnalyticsReport>();
      final service = AdminAppAnalyticsService(
        userId: 'admin1',
        currentAdminId: () => verified,
        fetch: (_) => pending.future,
      );
      final request = service.load(period);
      verified = 'admin2';
      pending.complete(report);
      await expectLater(request, throwsA(AdminAppAnalyticsFailure.forbidden));
      await expectLater(
        service.load(period),
        throwsA(AdminAppAnalyticsFailure.forbidden),
      );
    },
  );

  testWidgets('load is deferred and the period can be changed independently', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(340, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final periods = <AdminAppAnalyticsPeriod>[];
    final model = AdminAppAnalyticsViewModel(
      AdminAppAnalyticsService(
        userId: 'admin1',
        currentAdminId: () => 'admin1',
        fetch: (period) async {
          periods.add(period);
          return period == AdminAppAnalyticsPeriod.days7
              ? AdminAppAnalyticsReport.fromJson({
                  ..._payload(),
                  'hasData': false,
                })
              : report;
        },
      ),
    );
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [AdminAppAnalyticsSection(viewModel: model)],
          ),
        ),
      ),
    );
    expect(periods, isEmpty);
    await tester.tap(find.text('Actividad de la aplicación'));
    await tester.pumpAndSettle();
    expect(periods, [AdminAppAnalyticsPeriod.days30]);
    expect(find.text('Usuarios activos'), findsOneWidget);
    expect(find.text('Tiempo medio de interacción'), findsOneWidget);
    expect(find.text('10 s'), findsOneWidget);
    expect(find.text('Aperturas del catálogo'), findsOneWidget);
    expect(find.text('Aperturas del mapa'), findsOneWidget);
    expect(find.text('Filtros del mapa utilizados'), findsOneWidget);
    expect(find.text('Búsquedas en catálogo'), findsOneWidget);
    expect(find.text('Selecciones del autocompletado'), findsOneWidget);
    expect(find.text('Publicaciones creadas'), findsOneWidget);
    await tester.tap(find.text('7 días'));
    await tester.pumpAndSettle();
    expect(periods, [
      AdminAppAnalyticsPeriod.days30,
      AdminAppAnalyticsPeriod.days7,
    ]);
    expect(
      find.text('Aún no hay datos de uso para este período.'),
      findsOneWidget,
    );
    expect(find.text('Usuarios activos'), findsNothing);
  });
}

Map<String, Object> _payload() => {
  'start': '2026-11-07',
  'end': '2026-12-06',
  'fetchedAt': '2026-12-06T16:00:00Z',
  'hasData': true,
  'totals': {
    'activeUsers': 12,
    'sessions': 8,
    'screenViews': 20,
    'engagementSeconds': 121.5,
    'eventCount': 15,
  },
  'screens': [
    {'name': 'catalogo', 'count': 8},
    {'name': 'mapa', 'count': 4},
  ],
  'events': [
    {'name': 'catalog_search', 'count': 5},
    {'name': 'map_filter_used', 'count': 3},
    {'name': 'autocomplete_selected', 'count': 2},
    {'name': 'publication_created', 'count': 1},
  ],
};
