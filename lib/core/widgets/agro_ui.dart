import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/app_colors.dart';

abstract final class AgroUi {
  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double inset = 16;
  static const double gap = 12;
  static const double spaceLg = 24;
  static const double iconSmall = 20;
  static const double icon = 24;
  static const double radius = 18;
  static const corners = BorderRadius.all(Radius.circular(radius));
  static const outline = BorderSide(color: AppColors.divider);
  static const panelShape = RoundedRectangleBorder(
    borderRadius: corners,
    side: outline,
  );
  static const lightSystemBars = SystemUiOverlayStyle(
    statusBarColor: AppColors.background,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: AppColors.background,
    systemNavigationBarDividerColor: AppColors.background,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );

  static InputDecoration search(String hint, {Widget? action}) =>
      InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: action,
        border: const OutlineInputBorder(
          borderRadius: corners,
          borderSide: outline,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: corners,
          borderSide: outline,
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: corners,
          borderSide: BorderSide(color: AppColors.primary, width: 2),
        ),
        filled: true,
        fillColor: AppColors.surface,
        hintStyle: const TextStyle(color: AppColors.textSecondary),
      );
}

class AgroPanel extends StatelessWidget {
  const AgroPanel({
    super.key,
    required this.child,
    this.color = AppColors.surface,
    this.padding = const EdgeInsets.all(AgroUi.inset),
    this.onTap,
  });

  final Widget child;
  final Color color;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final body = Padding(padding: padding, child: child);
    return Material(
      color: color,
      shape: AgroUi.panelShape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? body : InkWell(onTap: onTap, child: body),
    );
  }
}

class AgroChoiceChip extends StatelessWidget {
  const AgroChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label),
    selected: selected,
    onSelected: (_) => onTap(),
    showCheckmark: true,
    checkmarkColor: AppColors.surface,
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
    backgroundColor: AppColors.primarySurface,
    selectedColor: AppColors.primary,
    labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
      color: selected ? AppColors.surface : AppColors.primaryDark,
      fontWeight: FontWeight.w600,
    ),
    side: BorderSide(color: selected ? AppColors.primary : AppColors.divider),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(8)),
    ),
  );
}

class AgroTag extends StatelessWidget {
  const AgroTag(
    this.label, {
    super.key,
    this.muted = false,
    this.style,
    this.multiline = false,
  });

  final String label;
  final bool muted;
  final TextStyle? style;
  final bool multiline;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: muted ? AppColors.surfaceVariant : AppColors.primarySurface,
      borderRadius: const BorderRadius.all(Radius.circular(8)),
    ),
    child: Text(
      label,
      maxLines: multiline ? null : 1,
      overflow: multiline ? TextOverflow.clip : TextOverflow.ellipsis,
      style: (style ?? Theme.of(context).textTheme.labelMedium)?.copyWith(
        fontWeight: FontWeight.w700,
        color: muted ? AppColors.textSecondary : AppColors.primaryDark,
      ),
    ),
  );
}
