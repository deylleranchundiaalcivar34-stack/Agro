import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/analytics/usage_analytics.dart';
import 'package:proyecto_agro/core/analytics/usage_analytics_consent.dart';

Future<UsageAnalytics> _restoreAnalytics({
  required Future<void> Function(bool?) writePreference,
  required List<bool> collectionStates,
}) async {
  final analytics = UsageAnalytics(
    sdkAvailable: true,
    readPreference: () async => null,
    writePreference: writePreference,
    configureCollection: (enabled) async => collectionStates.add(enabled),
    logEvent: (_) async {},
    logScreen: (_) async {},
  );
  addTearDown(analytics.dispose);
  analytics.setMarketplaceSession(true);
  await analytics.restore();
  return analytics;
}

Widget _app(UsageAnalytics analytics, Widget child) =>
    ChangeNotifierProvider<UsageAnalytics>.value(
      value: analytics,
      child: MaterialApp(home: Scaffold(body: child)),
    );

const _saveError = 'No se pudo guardar tu preferencia. Intenta de nuevo.';

void main() {
  testWidgets(
    'rechaza estadísticas y permite revisar la decisión en Seguridad',
    (tester) async {
      final storedChoices = <bool?>[];
      final collectionStates = <bool>[];
      final analytics = await _restoreAnalytics(
        writePreference: (allowed) async => storedChoices.add(allowed),
        collectionStates: collectionStates,
      );
      expect(collectionStates, [false]);
      await tester.pumpWidget(
        _app(analytics, const UsageAnalyticsConsentBanner()),
      );
      expect(find.text('Permitir estadísticas'), findsOneWidget);
      await tester.tap(find.text('Continuar sin compartir'));
      await tester.pumpAndSettle();
      expect(analytics.consent, isFalse);
      expect(collectionStates, [false]);
      expect(find.text('Estadísticas de uso'), findsNothing);

      await tester.pumpWidget(
        _app(analytics, const UsageAnalyticsPrivacySection()),
      );
      await tester.pumpAndSettle();
      final toggle = find.widgetWithText(SwitchListTile, 'Estadísticas de uso');
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(find.textContaining('este dispositivo'), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(storedChoices, [false, true]);
      expect(collectionStates, [false, true]);
    },
  );

  testWidgets('mantiene el aviso disponible si guardar la aceptación falla', (
    tester,
  ) async {
    final collectionStates = <bool>[];
    final analytics = await _restoreAnalytics(
      writePreference: (_) async => throw StateError('Sin almacenamiento'),
      collectionStates: collectionStates,
    );
    await tester.pumpWidget(
      _app(analytics, const UsageAnalyticsConsentBanner()),
    );

    await tester.tap(find.text('Permitir estadísticas'));
    await tester.pumpAndSettle();
    expect(analytics.consent, isNull);
    expect(collectionStates, [false]);
    expect(find.text('Continuar sin compartir'), findsOneWidget);
    expect(find.text(_saveError), findsOneWidget);
  });

  testWidgets('informa si falla el guardado del rechazo con el aviso cerrado', (
    tester,
  ) async {
    final storedChoice = Completer<void>();
    final collectionStates = <bool>[];
    final analytics = await _restoreAnalytics(
      writePreference: (_) => storedChoice.future,
      collectionStates: collectionStates,
    );
    await tester.pumpWidget(
      _app(analytics, const UsageAnalyticsConsentBanner()),
    );

    await tester.tap(find.text('Continuar sin compartir'));
    await tester.pump();
    expect(find.text('Estadísticas de uso'), findsNothing);
    storedChoice.completeError(StateError('Sin almacenamiento'));
    await tester.pumpAndSettle();
    expect(analytics.consent, isFalse);
    expect(collectionStates, [false]);
    expect(find.text(_saveError), findsOneWidget);
  });
}
