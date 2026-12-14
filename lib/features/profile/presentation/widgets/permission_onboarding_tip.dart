import '../../../../core/router/navigation.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';

class PermissionOnboardingTip extends StatelessWidget {
  const PermissionOnboardingTip({super.key});

  @override
  Widget build(BuildContext context) {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return const SizedBox.shrink();
    }
    final userId = context.select((AuthViewModel auth) {
      final user = auth.currentUser;
      return user?.userMetadata?['show_device_permissions_tip'] == true
          ? user?.id
          : null;
    });
    return userId == null
        ? const SizedBox.shrink()
        : _PermissionTip(key: ValueKey(userId), userId: userId);
  }
}

class _PermissionTip extends StatefulWidget {
  const _PermissionTip({super.key, required this.userId});

  final String userId;

  @override
  State<_PermissionTip> createState() => _PermissionTipState();
}

class _PermissionTipState extends State<_PermissionTip> {
  bool _visible = false;
  String get _dismissedKey => 'device_permissions_tip_seen_${widget.userId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final preferences = await SharedPreferences.getInstance();
    final dismissed = preferences.getBool(_dismissedKey) ?? false;
    if (mounted && !dismissed) setState(() => _visible = true);
  }

  Future<void> _dismiss() async {
    setState(() => _visible = false);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_dismissedKey, true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    const ink = AppColors.warningText;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Material(
        color: AppColors.warningSurface,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
          child: Row(
            children: [
              const Icon(Icons.tips_and_updates_outlined, color: ink),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Configura tus permisos',
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(color: ink, fontWeight: FontWeight.w700),
                    ),
                    const Text(
                      'Elige qué accesos dar a Agro+.',
                      style: TextStyle(color: ink),
                    ),
                    TextButton(
                      onPressed: () {
                        _dismiss();
                        context.pushOnce(AppRoutes.profileSecurity);
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: ink,
                        alignment: Alignment.centerLeft,
                        padding: EdgeInsets.zero,
                      ),
                      child: const Text('Abrir permisos'),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Omitir guía de permisos',
                onPressed: _dismiss,
                icon: const Icon(Icons.close_rounded, color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
