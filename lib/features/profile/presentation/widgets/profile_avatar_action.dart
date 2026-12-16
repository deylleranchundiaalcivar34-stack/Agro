import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import 'account_navigation_drawer.dart';
import 'public_profile_avatar.dart';

/// Abre las opciones de cuenta desde el avatar.
class ProfileAvatarAction extends StatelessWidget {
  const ProfileAvatarAction({super.key});

  @override
  Widget build(BuildContext context) {
    final (initial, imageUrl) = context.select(
      (AuthViewModel auth) => (auth.userInitial, auth.profile?.avatarUrl),
    );
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: IconButton(
        tooltip: 'Abrir menú de cuenta',
        onPressed: () => AccountNavigationDrawer.open(context),
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          backgroundColor: Colors.transparent,
          foregroundColor: AppColors.surface,
          shape: const CircleBorder(),
        ),
        icon: PublicProfileAvatar(
          radius: 20,
          initial: initial,
          imageUrl: imageUrl,
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.primaryDark,
        ),
      ),
    );
  }
}
