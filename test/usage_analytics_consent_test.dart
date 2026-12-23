import 'dart:async';

import 'package:flutter/material.dart';
import 'package:proyecto_agro/core/widgets/agro_feedback.dart';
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
  for (final layout in [(320.0, 1.0), (320.0, 1.6), (720.0, 1.0)]) {
    testWidgets(
      'consentimiento legible y separado a ${layout.$1}, texto ${layout.$2}',
      (tester) async {
        tester.view.physicalSize = Size(layout.$1, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final collection = <bool>[];
        final analytics = await _restoreAnalytics(
          writePreference: (_) async {},
          collectionStates: collection,
        );
        await tester.pumpWidget(
          _app(
            analytics,
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(layout.$2)),
              child: const SingleChildScrollView(
                child: UsageAnalyticsConsentBanner(),
              ),
            ),
          ),
        );
        final decline = tester.getRect(
          find.widgetWithText(OutlinedButton, 'Continuar sin compartir'),
        );
        final accept = tester.getRect(
          find.widgetWithText(FilledButton, 'Permitir estadísticas'),
        );
        if (layout.$1 < 560) {
          expect(accept.top - decline.bottom, greaterThanOrEqualTo(8));
          expect(accept.left, decline.left);
          expect(accept.width, decline.width);
        } else {
          final separation = accept.top >= decline.bottom
              ? accept.top - decline.bottom
              : accept.left - decline.right;
          expect(separation, greaterThanOrEqualTo(8));
        }
        expect(analytics.consent, isNull);
        expect(collection, [false]);
        expect(tester.takeException(), isNull);
      },
    );
  }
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
    final errorText = tester.widget<RichText>(
      find.descendant(
        of: find.text(_saveError),
        matching: find.byType(RichText),
      ),
    );
    expect(errorText.text.style?.color, AgroFeedbackKind.error.foreground);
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
