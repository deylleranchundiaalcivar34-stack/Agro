import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';

/// Proporciona una estructura compartida para pantallas de perfil.
class ProfileSubpage extends StatelessWidget {
  const ProfileSubpage({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.onBack,
    this.backEnabled = true,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final bool backEnabled;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AgroPageAppBar(
      title: title,
      actions: actions,
      onBack: onBack,
      backEnabled: backEnabled,
      logoKey: const Key('agro-subpage-logo'),
    ),
    body: SafeArea(top: false, child: child),
  );
}
