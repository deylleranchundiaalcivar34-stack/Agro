import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/widgets/agro_select_field.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_statistics.dart';
import 'package:proyecto_agro/features/admin/data/services/admin_report_encoder.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_dashboard_view.dart';
import 'package:proyecto_agro/features/admin/presentation/views/admin_reports_view.dart';

void main() {
  const report = AdminReport(
    title: 'Categorías agrícolas',
    headers: ['Categoría', 'Publicaciones'],
    rows: [
      ['=2+3', 9],
      [' "Raíz", húmeda', 2],
    ],
  );
  final range = AdminReportRange(
    DateTime.utc(2026, 11, 30),
    DateTime.utc(2026, 12, 6),
  );
  final generatedAt = DateTime.utc(2026, 12, 6, 15);

  test('periods use inclusive dates in continental Ecuador', () {
    final period = AdminReportRange.recent(
      7,
      now: DateTime.utc(2026, 12, 6, 3),
    );
    expect(period.label, '2026-11-29 a 2026-12-05');
    expect(period.days, 7);
  });

  test('CSV preserves UTF-8, escapes commas and neutralizes formulas', () {
    final bytes = AdminReportEncoder.encode(
      report,
      range,
      generatedAt,
      AdminReportFormat.csv,
    );
    expect(bytes.take(3), [0xef, 0xbb, 0xbf]);
    final csv = utf8.decode(bytes);
    expect(csv, contains('"AGRO+","Categorías agrícolas"\r\n'));
    expect(csv, contains('"\'=2+3",9\r\n'));
    expect(csv, contains('" ""Raíz"", húmeda",2\r\n'));
    expect(csv, contains('"Total",11\r\n'));
  });

  test('XLSX contains an OOXML workbook with typed cells', () {
    final bytes = AdminReportEncoder.encode(
      report,
      range,
      generatedAt,
      AdminReportFormat.xlsx,
    );
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    final names = archive.files.map((entry) => entry.name);
    expect(
      names,
      containsAll([
        '[Content_Types].xml',
        '_rels/.rels',
        'xl/workbook.xml',
        'xl/_rels/workbook.xml.rels',
        'xl/styles.xml',
        'xl/worksheets/sheet1.xml',
      ]),
    );
    final sheet = utf8.decode(
      archive.findFile('xl/worksheets/sheet1.xml')!.content,
    );
    expect(sheet, contains('t="inlineStr"'));
    expect(sheet, contains('>=2+3<'));
    expect(sheet, contains('<v>11</v>'));
    expect(sheet, isNot(contains('<f>')));
  });

  testWidgets('dashboard switches periods and shows the selected bar details', (
    tester,
  ) async {
    final queries = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminDashboardView(
            loader: (range) async {
              queries.add(range.days);
              return _statistics(range);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(queries, [30]);
    await tester.tap(find.text('7 días'));
    await tester.pumpAndSettle();
    expect(queries, [30, 7]);
    final scrollable = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    final barY = tester.getCenter(find.text('Preventa')).dy;
    position.jumpTo(position.pixels + barY - 300);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preventa'));
    await tester.pumpAndSettle();
    expect(find.text('Preventa · 9 publicaciones'), findsOneWidget);
  });

  testWidgets('dashboard shows real totals when history is unavailable', (
    tester,
  ) async {
    var fallbackCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminDashboardView(
            loader: (_) async => throw AdminStatisticsFailure.unavailable,
            loadAvailableTotals: () async {
              fallbackCalls++;
              return {'usuarios': 23, 'publicaciones': 5};
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fallbackCalls, 1);
    expect(find.text('23'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('Totales acumulados'), findsOneWidget);
    expect(find.text('Actividad del período'), findsNothing);
    expect(find.text('7 días'), findsNothing);
  });

  testWidgets(
    'missing statistics RPC has an honest fallback and disables reports',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminReportsView(
              loader: (_) async => throw AdminStatisticsFailure.unavailable,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('aún no están habilitados'), findsOneWidget);
      expect(find.text('Guardar'), findsNothing);
      expect(find.text('Compartir'), findsNothing);
    },
  );

  testWidgets('reports dispatch valid files to Android save and share', (
    tester,
  ) async {
    const channel = MethodChannel('agro/admin_report_files');
    final messages = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      messages.add(call);
      return true;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminReportsView(loader: (range) async => _statistics(range)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(messages.single.method, 'save');
    expect(messages.single.arguments['name'], endsWith('.xlsx'));
    expect((messages.single.arguments['bytes'] as List<int>).take(2), [
      0x50,
      0x4b,
    ]);

    await tester.tap(find.byType(AgroSelectField<AdminReportType>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Referencias del catálogo'));
    await tester.pumpAndSettle();
    expect(find.text('Inventario actual del catálogo agrícola.'), findsWidgets);

    await tester.tap(find.byType(AgroSelectField<AdminReportFormat>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'CSV (.csv)'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Compartir'));
    await tester.pumpAndSettle();
    expect(messages.last.method, 'share');
    expect(messages.last.arguments['name'], contains('-references-'));
    expect(messages.last.arguments['name'], endsWith('.csv'));
    expect(messages.last.arguments['mimeType'], AdminReportFormat.csv.mimeType);
    debugDefaultTargetPlatformOverride = null;
  });
}

AdminStatistics _statistics(AdminReportRange range) => AdminStatistics.fromMap({
  'totales': {
    'usuarios': 10,
    'publicaciones': 12,
    'visibles': 11,
    'categorias': 3,
    'referencias': 4,
    'sinonimos': 2,
    'productores': 2,
    'compradores': 7,
    'administradores': 1,
    'disponibles': 8,
  },
  'periodo_previo': {'usuarios': 1, 'publicaciones': 2},
  'dias': [
    {
      'fecha': AdminReportRange.isoDate(range.end),
      'usuarios': 3,
      'productores': 1,
      'compradores': 2,
      'administradores': 0,
      'publicaciones': 9,
      'visibles': 8,
      'disponibles': 6,
    },
  ],
  'fases': [
    {'nombre': 'Preventa', 'total': 9},
  ],
  'categorias': [],
  'provincias': [],
  'productos': [],
  'referencias': [],
});
