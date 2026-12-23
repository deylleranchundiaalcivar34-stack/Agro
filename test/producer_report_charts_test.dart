import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/admin/data/models/admin_statistics.dart';
import 'package:proyecto_agro/features/producer_reports/presentation/producer_report_charts.dart';

void main() {
  final range = AdminReportRange(DateTime(2026, 12, 1), DateTime(2026, 12, 7));
  Future<void> render(WidgetTester tester, List<AdminCount> values) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProducerReportTimeline(values: values, range: range),
            ),
          ),
        ),
      );

  testWidgets('uno o dos registros se leen sin inventar una tendencia', (
    tester,
  ) async {
    await render(tester, const [
      AdminCount('2026-12-02', 9),
      AdminCount('2026-12-05', 2),
    ]);
    expect(find.byType(ProducerReportComparison), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.textContaining('Máximo diario'), findsNothing);
  });

  testWidgets(
    'la evolución no une fechas ausentes y conserva sus cifras exactas',
    (tester) async {
      await render(tester, const [
        AdminCount('2026-12-01', 2),
        AdminCount('2026-12-02', 9),
        AdminCount('2026-12-05', 3),
      ]);
      expect(find.text('Máximo diario: 9 solicitudes'), findsOneWidget);
      final plot = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter != null,
      );
      // Tres guías y un enlace entre días consecutivos; el salto al día 5 queda abierto.
      expect(plot, paintsExactlyCountTimes(#drawLine, 4));
      expect(plot, paintsExactlyCountTimes(#drawCircle, 3));
      await tester.ensureVisible(find.text('Ver cifras por día'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver cifras por día'));
      await tester.pumpAndSettle();
      expect(find.text('9 solicitudes'), findsOneWidget);
      expect(find.text('2026-12-05'), findsOneWidget);
      expect(find.text('2026-12-03'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'sin conteos positivos o fechas válidas no se fabrica una curva',
    (tester) async {
      await render(tester, const [
        AdminCount('2026-12-01', 0),
        AdminCount('2026-12-02', 0),
        AdminCount('2026-12-03', 0),
      ]);
      expect(find.text('Sin registros para mostrar.'), findsOneWidget);
      expect(find.textContaining('Máximo diario: 1'), findsNothing);
      await render(tester, const [
        AdminCount('2026-12-01', 1),
        AdminCount('sin fecha', 2),
        AdminCount('2026-12-03', 3),
      ]);
      expect(find.byType(ProducerReportComparison), findsOneWidget);
      expect(find.text('sin fecha'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
