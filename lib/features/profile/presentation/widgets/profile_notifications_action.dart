import '../../../../core/constants/agro_icons.dart';
import '../../../../core/router/navigation.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../viewmodels/profile_notifications_viewmodel.dart';

class ProfileNotificationsAction extends StatelessWidget {
  const ProfileNotificationsAction({super.key});

  @override
  Widget build(BuildContext context) {
    final unread = context.select<ProfileNotificationsViewModel?, int>(
      (inbox) => inbox?.unreadCount ?? 0,
    );
    return Semantics(
      value: unread > 0 ? '$unread sin leer' : null,
      child: IconButton(
        tooltip: 'Notificaciones',
        onPressed: () => context.pushOnce(AppRoutes.profileNotifications),
        icon: Badge(
          isLabelVisible: unread > 0,
          label: ExcludeSemantics(child: Text(unread > 99 ? '99+' : '$unread')),
          backgroundColor: AppColors.warning,
          textColor: AppColors.textPrimary,
          child: const Icon(AgroIcons.notifications),
        ),
      ),
    );
  }
}
