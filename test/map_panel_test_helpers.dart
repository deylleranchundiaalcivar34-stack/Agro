import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/map/presentation/widgets/agro_map_panel.dart';

Future<void> revealPanel(WidgetTester tester, Finder target) async {
  final panels = find.byType(AgroMapPanel);
  final panel = tester.widget<AgroMapPanel>(panels.last);
  panel.controller.jumpTo(AgroMapPanel.maximum);
  await tester.pumpAndSettle();
  final scrolling = find
      .descendant(of: panels.last, matching: find.byType(Scrollable))
      .first;
  tester.state<ScrollableState>(scrolling).position.jumpTo(0);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(target, 100, scrollable: scrolling);
  await tester.pumpAndSettle();
}
