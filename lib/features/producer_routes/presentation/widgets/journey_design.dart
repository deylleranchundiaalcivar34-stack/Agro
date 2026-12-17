import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_ui.dart';

/// Ajustes del tema de AGRO+ limitados al módulo, incluidas rutas y diálogos.
class JourneyDesign extends StatelessWidget {
  const JourneyDesign({super.key, required this.builder});
  final WidgetBuilder builder;
  static final destructive = TextButton.styleFrom(
    foregroundColor: AppColors.error,
  );
  static final destructiveFilled = FilledButton.styleFrom(
    backgroundColor: AppColors.error,
    foregroundColor: AppColors.surface,
  );

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
    );
    final action = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      shape: const WidgetStatePropertyAll(shape),
      textStyle: WidgetStatePropertyAll(base.textTheme.labelLarge),
      tapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
    );
    return Theme(
      data: base.copyWith(
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: base.colorScheme.copyWith(
          primary: AppColors.primary,
          onPrimary: AppColors.surface,
          primaryContainer: AppColors.primarySurface,
          onPrimaryContainer: AppColors.primaryDark,
          error: AppColors.error,
        ),
        materialTapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
        inputDecorationTheme: base.inputDecorationTheme.copyWith(
          filled: true,
          fillColor: WidgetStateColor.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? AppColors.surfaceVariant
                : AppColors.surface,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
          disabledBorder: OutlineInputBorder(
            borderRadius: AgroUi.corners,
            borderSide: const BorderSide(color: AppColors.divider),
          ),
        ),
        progressIndicatorTheme: base.progressIndicatorTheme.copyWith(
          color: AppColors.primary,
          linearTrackColor: AppColors.primarySurface,
          linearMinHeight: 3,
        ),
        popupMenuTheme: base.popupMenuTheme.copyWith(
          color: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: shape,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: base.elevatedButtonTheme.style?.merge(action) ?? action,
        ),
        textTheme: base.textTheme.copyWith(
          bodySmall: base.textTheme.bodySmall?.copyWith(
            fontSize: 14,
            color: AppColors.textSecondary,
          ),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(
            fontSize: 14,
            height: 1.4,
          ),
          titleSmall: base.textTheme.titleSmall?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
          titleMedium: base.textTheme.titleMedium?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
          titleLarge: base.textTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
          headlineSmall: base.textTheme.headlineSmall?.copyWith(fontSize: 22),
          labelLarge: base.textTheme.labelLarge?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: base.filledButtonTheme.style?.merge(action) ?? action,
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: base.outlinedButtonTheme.style?.merge(action) ?? action,
        ),
        textButtonTheme: TextButtonThemeData(
          style: base.textButtonTheme.style?.merge(action) ?? action,
        ),
        iconButtonTheme: IconButtonThemeData(
          style:
              base.iconButtonTheme.style?.copyWith(
                minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
                visualDensity: VisualDensity.standard,
              ) ??
              const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size(48, 48)),
              ),
        ),
        cardTheme: base.cardTheme.copyWith(
          elevation: 0,
          color: AppColors.surface,
          shape: AgroUi.panelShape,
        ),
        dialogTheme: base.dialogTheme.copyWith(
          backgroundColor: AppColors.surface,
          elevation: 0,
          shape: AgroUi.panelShape,
        ),
        chipTheme: base.chipTheme.copyWith(
          selectedColor: AppColors.primary,
          backgroundColor: AppColors.surfaceVariant,
          checkmarkColor: AppColors.surface,
          labelStyle: (base.textTheme.labelLarge ?? const TextStyle()).copyWith(
            color: WidgetStateColor.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? AppColors.textSecondary
                  : states.contains(WidgetState.selected)
                  ? AppColors.surface
                  : AppColors.primaryDark,
            ),
          ),
        ),
        listTileTheme: base.listTileTheme.copyWith(
          minVerticalPadding: 8,
          horizontalTitleGap: 12,
          iconColor: AppColors.primary,
          titleTextStyle: base.textTheme.titleSmall,
          subtitleTextStyle: base.textTheme.bodyMedium,
        ),
        dividerTheme: base.dividerTheme.copyWith(
          color: AppColors.divider,
          thickness: 1,
          space: 24,
        ),
      ),
      child: Builder(builder: builder),
    );
  }
}

Future<T?> showJourneyDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showDialog<T>(
  context: context,
  builder: (_) => JourneyDesign(builder: builder),
);
