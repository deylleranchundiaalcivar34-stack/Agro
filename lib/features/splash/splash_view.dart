import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_routes.dart';
import '../../core/widgets/agro_ui.dart';
import '../../core/widgets/agro_brand_loading.dart';
import '../auth/presentation/viewmodels/auth_viewmodel.dart';

class SplashView extends StatefulWidget {
  const SplashView({
    super.key,
    this.autoNavigate = true,
    this.errorMessage,
    this.onRetry,
  });
  final bool autoNavigate;
  final String? errorMessage;
  final VoidCallback? onRetry;
  @override
  State<SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<SplashView> {
  @override
  void initState() {
    super.initState();
    if (widget.autoNavigate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final auth = context.read<AuthViewModel>();
        context.go(
          auth.isVerifiedAdministrator
              ? AppRoutes.adminHome
              : auth.isAuthenticated
              ? AppRoutes.home
              : AppRoutes.welcome,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: AgroUi.lightSystemBars,
    child: Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 48).clamp(
                  0,
                  double.infinity,
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(
                      key: const ValueKey('startup-content'),
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const AgroBrandMark(size: 112),
                        const SizedBox(height: 20),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Agro+',
                            maxLines: 1,
                            softWrap: false,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  color: AppColors.primaryDark,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            widget.errorMessage ?? 'Preparando tu espacio...',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (widget.errorMessage != null)
                          TextButton.icon(
                            onPressed: widget.onRetry,
                            icon: const Icon(Icons.refresh_outlined),
                            label: const Text('Reintentar'),
                          )
                        else
                          const AgroBrandProgress(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
