import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../constants/app_colors.dart';
import '../constants/app_routes.dart';
import 'agro_logo.dart';

class AgroPageAppBar extends StatelessWidget implements PreferredSizeWidget {
  const AgroPageAppBar({
    super.key,
    this.appBarKey,
    this.neutral = false,
    required this.title,
    this.titleContent,
    this.actions = const [],
    this.showBackButton = true,
    this.backTooltip = 'Volver',
    this.onBack,
    this.backEnabled = true,
    this.logoKey = const Key('agro-page-logo'),
  });

  final bool neutral;
  final Key? appBarKey;
  final String title;
  final Widget? titleContent;
  final List<Widget> actions;
  final bool showBackButton;
  final String backTooltip;
  final VoidCallback? onBack;
  final bool backEnabled;
  final Key? logoKey;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    key: appBarKey,
    automaticallyImplyLeading: false,
    centerTitle: false,
    titleSpacing: showBackButton ? 0 : 16,
    leading: showBackButton
        ? IconButton(
            tooltip: backTooltip,
            onPressed: backEnabled ? (onBack ?? () => _goBack(context)) : null,
            icon: const Icon(Icons.arrow_back_rounded),
          )
        : null,
    backgroundColor: neutral ? AppColors.surface : AppColors.primary,
    foregroundColor: neutral ? AppColors.textPrimary : AppColors.surface,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    systemOverlayStyle: SystemUiOverlayStyle(
      statusBarColor: neutral ? AppColors.surface : AppColors.primary,
      statusBarIconBrightness: neutral ? Brightness.dark : Brightness.light,
      statusBarBrightness: neutral ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: AppColors.surface,
      systemNavigationBarDividerColor: AppColors.surface,
      systemNavigationBarIconBrightness: Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    ),
    titleTextStyle: Theme.of(context).textTheme.titleMedium?.copyWith(
      color: neutral ? AppColors.textPrimary : AppColors.surface,
      fontWeight: neutral ? FontWeight.w600 : FontWeight.w700,
    ),
    title: Row(
      children: [
        if (!showBackButton) ...[
          AgroLogo(key: logoKey, size: 30, filterQuality: FilterQuality.low),
          const SizedBox(width: 10),
        ],
        Expanded(
          child:
              titleContent ??
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
    actions: actions,
    bottom: PreferredSize(
      preferredSize: const Size.fromHeight(1),
      child: Divider(
        height: 1,
        thickness: 1,
        color: AppColors.surface.withValues(alpha: .18),
      ),
    ),
  );

  void _goBack(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }
}
