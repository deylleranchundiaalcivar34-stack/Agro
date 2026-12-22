import 'agro_feedback.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../constants/app_colors.dart';
import '../constants/app_durations.dart';
import '../constants/app_routes.dart';

const addPhotoPermissionMessage =
    'Activa Cámara y galería para añadir una foto.';

void showPermissionNotice(
  BuildContext context,
  String message, {
  String actionLabel = 'Abrir permisos',
  VoidCallback? onAction,
}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..removeCurrentSnackBar()
    ..showAgroSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(color: AppColors.warningText),
        ),
        backgroundColor: AppColors.warningSurface,
        behavior: SnackBarBehavior.floating,
        showCloseIcon: true,
        closeIconColor: AppColors.warningText,
        action: SnackBarAction(
          textColor: AppColors.warningText,
          label: actionLabel,
          onPressed:
              onAction ??
              () {
                if (context.mounted) context.push(AppRoutes.profileSecurity);
              },
        ),
      ),
      snackBarAnimationStyle: AnimationStyle(
        duration: AppDurations.resolve(
          context,
          const Duration(milliseconds: 160),
        ),
        reverseDuration: AppDurations.resolve(
          context,
          const Duration(milliseconds: 120),
        ),
      ),
    );
}
