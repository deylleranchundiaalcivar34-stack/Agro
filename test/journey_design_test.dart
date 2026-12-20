import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:proyecto_agro/core/constants/app_colors.dart';
import 'package:proyecto_agro/core/theme/app_theme.dart';
import 'package:proyecto_agro/features/producer_routes/data/models/producer_journey.dart';
import 'package:proyecto_agro/features/producer_routes/data/repositories/journey_schedule_repository.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/viewmodels/journey_schedules_viewmodel.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/views/journey_schedule_form.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_design.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_feedback.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/journey_stop_tile.dart';
import 'package:proyecto_agro/features/producer_routes/presentation/widgets/visit_duration_selector.dart';

import 'journey_schedule_test.dart' show journey;

Widget app(Widget child, {double scale = 1, double keyboard = 0}) =>
    MaterialApp(
      builder: (context, body) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          viewInsets: EdgeInsets.only(bottom: keyboard),
          disableAnimations: true,
        ),
        child: body!,
      ),
      home: child,
    );

void main() {
  testWidgets('chips reales conservan contraste al cambiar de selección', (
    tester,
  ) async {
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: JourneyDesign(
          builder: (_) => StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: ChoiceChip(
                label: const Text('Borradores'),
                selected: selected,
                onSelected: (value) => setState(() => selected = value),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Color? renderedColor() => tester
        .widget<RichText>(
          find
              .descendant(
                of: find.byType(ChoiceChip),
                matching: find.byType(RichText),
              )
              .first,
        )
        .text
        .style
        ?.color;
    expect(renderedColor(), AppColors.primaryDark);
    await tester.tap(find.text('Borradores'));
    await tester.pumpAndSettle();
    expect(renderedColor(), AppColors.surface);
  });

  testWidgets(
    'tema de Recorridos no modifica el tema externo; selección con contraste y acciones de 48 px',
    (tester) async {
      late ThemeData outer, inner;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) {
              outer = Theme.of(context);
              return JourneyDesign(
                builder: (context) {
                  inner = Theme.of(context);
                  return const Scaffold(
                    body: VisitDurationSelector(value: 15, onChanged: ignore),
                  );
                },
              );
            },
          ),
        ),
      );
      expect(inner.colorScheme.primary, AppColors.primary);
      expect(outer.colorScheme.primary, isNot(AppColors.primary));
      expect(inner.cardTheme.elevation, 0);
      expect(
        inner.filledButtonTheme.style!.minimumSize!.resolve({}),
        const Size(48, 48),
      );
      final label = WidgetStateProperty.resolveAs<Color?>(
        inner.chipTheme.labelStyle!.color,
        {WidgetState.selected},
      );
      expect(label, AppColors.surface);
      final contrast =
          (label!.computeLuminance() + .05) /
          (inner.chipTheme.selectedColor!.computeLuminance() + .05);
      expect(contrast, greaterThanOrEqualTo(4.5));
      final semantics = tester.ensureSemantics();
      expect(tester, meetsGuideline(androidTapTargetGuideline));
      expect(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    },
  );

  testWidgets(
    'componentes a 320 px con texto doble mantienen acciones y mensajes accesibles',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var retries = 0;
      await tester.pumpWidget(
        app(
          JourneyDesign(
            builder: (_) => Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    const VisitDurationSelector(value: 30, onChanged: ignore),
                    JourneyStopTile(
                      stop: const JourneyStop(
                        name: 'Mercado de productores de Riobamba',
                        point: LatLng(-1.67, -78.65),
                      ),
                      index: 0,
                      count: 2,
                      label: 'A',
                      role: 'Origen',
                      enabled: true,
                      onAction: (_) {},
                    ),
                    JourneyFeedback(
                      'No se pudo cargar. Tus datos se conservan.',
                      isError: true,
                      onRetry: () => retries++,
                    ),
                  ],
                ),
              ),
            ),
          ),
          scale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Reintentar'));
      await tester.tap(find.text('Reintentar'));
      expect(retries, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'programación permite texto doble y teclado sin desbordamientos',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final model = JourneySchedulesViewModel(JourneyScheduleRepository());
      await tester.pumpWidget(
        app(
          JourneyScheduleForm(journey: journey, model: model),
          scale: 2,
          keyboard: 240,
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Semanal'), 100);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Semanal'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Semanal'), -100);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Semanal'))
            .selected,
        isTrue,
      );
      await tester.scrollUntilVisible(find.text('Guardar programación'), 100);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Guardar programación').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      model.dispose();
    },
  );
}

void ignore(int value) {}
