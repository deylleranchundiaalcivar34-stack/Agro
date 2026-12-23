import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import 'agro_ui.dart';

enum AgroFeedbackKind { success, information, warning, error }

extension AgroFeedbackPresentation on AgroFeedbackKind {
  IconData get icon => switch (this) {
    AgroFeedbackKind.success => Icons.check_circle_outline,
    AgroFeedbackKind.information => Icons.info_outline,
    AgroFeedbackKind.warning => Icons.warning_amber_rounded,
    AgroFeedbackKind.error => Icons.error_outline,
  };
  Color get foreground => switch (this) {
    AgroFeedbackKind.warning => AppColors.warningText,
    AgroFeedbackKind.error => AppColors.error,
    _ => AppColors.primaryDark,
  };
  Color get background => switch (this) {
    AgroFeedbackKind.warning => AppColors.warningSurface,
    AgroFeedbackKind.error => const Color(0xFFFFEDEA),
    AgroFeedbackKind.success => AppColors.primarySurface,
    AgroFeedbackKind.information => AppColors.surfaceVariant,
  };
}

class AgroAlert extends StatelessWidget {
  const AgroAlert(
    this.message, {
    super.key,
    this.kind = AgroFeedbackKind.information,
  });
  final String message;
  final AgroFeedbackKind kind;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.all(AgroUi.gap),
      decoration: BoxDecoration(
        color: kind.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: _FeedbackBody(kind: kind, child: Text(message)),
    ),
  );
}

class _FeedbackBody extends StatelessWidget {
  const _FeedbackBody({required this.kind, required this.child});
  final AgroFeedbackKind kind;
  final Widget child;
  @override
  Widget build(BuildContext context) => DefaultTextStyle.merge(
    style: Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: kind.foreground),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Icon(
            kind.icon,
            color: kind.foreground,
            size: AgroUi.iconSmall,
          ),
        ),
        const SizedBox(width: AgroUi.gap),
        Expanded(child: child),
      ],
    ),
  );
}

class AgroSnackBar extends SnackBar {
  AgroSnackBar({
    super.key,
    required Widget content,
    this.kind = AgroFeedbackKind.information,
    SnackBarAction? action,
    Duration duration = const Duration(seconds: 4),
    VoidCallback? onVisible,
  }) : super(
         content: _FeedbackBody(kind: kind, child: content),
         backgroundColor: kind.background,
         behavior: SnackBarBehavior.floating,
         margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
         padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
         showCloseIcon: false,
         duration: duration,
         onVisible: onVisible,
         action: action == null
             ? null
             : SnackBarAction(
                 label: action.label,
                 onPressed: action.onPressed,
                 textColor: kind.foreground,
               ),
         shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
       );
  final AgroFeedbackKind kind;
}

extension AgroMessengerFeedback on ScaffoldMessengerState {
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showAgroSnackBar(
    SnackBar notice, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    final kind = notice.backgroundColor == AppColors.error
        ? AgroFeedbackKind.error
        : notice.backgroundColor == AppColors.warningSurface
        ? AgroFeedbackKind.warning
        : AgroFeedbackKind.information;
    final bar = notice is AgroSnackBar
        ? notice
        : AgroSnackBar(
            content: notice.content,
            kind: kind,
            action: notice.action,
            duration: notice.duration,
            onVisible: notice.onVisible,
          );
    // Una sola respuesta visible, sin acumular mensajes de operaciones anteriores.
    clearSnackBars();
    removeCurrentSnackBar();
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return showSnackBar(
      bar,
      snackBarAnimationStyle: reduced
          ? AnimationStyle.noAnimation
          : snackBarAnimationStyle ??
                const AnimationStyle(
                  duration: Duration(milliseconds: 160),
                  reverseDuration: Duration(milliseconds: 120),
                ),
    );
  }
}
