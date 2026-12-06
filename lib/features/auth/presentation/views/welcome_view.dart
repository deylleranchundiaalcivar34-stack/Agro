import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/widgets/agro_brand_background.dart';
import '../../../../core/widgets/agro_loading.dart';
import '../../../../core/widgets/agro_logo.dart';
import '../../../../core/widgets/agro_ui.dart';

class WelcomeView extends StatefulWidget {
  const WelcomeView({super.key});

  @override
  State<WelcomeView> createState() => _WelcomeViewState();
}

class _WelcomeViewState extends State<WelcomeView> {
  static const _messages = [
    'Publica tus cosechas y conecta con compradores.',
    'Explora productos de productores agrícolas.',
    'Descubre zonas públicas y conversa por chat.',
  ];

  final _pages = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final title = text.headlineSmall?.copyWith(
      height: 1.18,
      fontWeight: FontWeight.w700,
      color: AppColors.surface,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: AppColors.primary,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        backgroundColor: AppColors.primary,
        body: AgroBrandBackground(
          backgroundKey: const ValueKey('welcome-background'),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 24,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _WelcomeBrand(),
                      const SizedBox(height: 40),
                      Center(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey('welcome-motif-$_index'),
                          tween: Tween(
                            begin: reduceMotion ? 1.0 : 0.0,
                            end: 1.0,
                          ),
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 520),
                          curve: const Cubic(0.23, 1, 0.32, 1),
                          builder: (context, progress, child) => Opacity(
                            opacity: 0.25 + progress * 0.75,
                            child: AgroLift(progress: progress, child: child!),
                          ),
                          child: _WelcomeEmblem(index: _index),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: scaler.scale(title?.fontSize ?? 24) * 3.7,
                        child: PageView.builder(
                          key: const ValueKey('welcome-phrases'),
                          controller: _pages,
                          itemCount: _messages.length,
                          onPageChanged: (index) =>
                              setState(() => _index = index),
                          itemBuilder: (_, index) => Center(
                            child: Text(
                              _messages[index],
                              textAlign: TextAlign.center,
                              style: title,
                            ),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var index = 0; index < _messages.length; index++)
                            Semantics(
                              selected: index == _index,
                              child: IconButton(
                                tooltip:
                                    'Frase ${index + 1} de ${_messages.length}',
                                onPressed: () => _pages.jumpToPage(index),
                                icon: Container(
                                  width: index == _index ? 22 : 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: AppColors.surface.withValues(
                                      alpha: index == _index ? 1 : .5,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: FilledButton(
                              onPressed: () => context.push(AppRoutes.login),
                              style: _buttonStyle(AppColors.surface),
                              child: const Text(
                                'Iniciar sesión',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: () => context.push(AppRoutes.register),
                              style: _buttonStyle(AppColors.primarySurface),
                              child: const Text(
                                'Crear cuenta',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () =>
                            context.push('${AppRoutes.login}?mode=admin'),
                        icon: const Icon(
                          Icons.admin_panel_settings_outlined,
                          size: 20,
                        ),
                        label: const Text('Acceso administrativo'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          foregroundColor: AppColors.surface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  ButtonStyle _buttonStyle(Color background) => FilledButton.styleFrom(
    minimumSize: const Size(0, 54),
    backgroundColor: background,
    foregroundColor: AppColors.primaryDark,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    shape: const RoundedRectangleBorder(borderRadius: AgroUi.corners),
  );
}

class _WelcomeBrand extends StatelessWidget {
  const _WelcomeBrand();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const CircleAvatar(
          radius: 40,
          backgroundColor: AppColors.surface,
          child: AgroLogo(
            size: 66,
            cacheWidth: 180,
            filterQuality: FilterQuality.medium,
          ),
        ),
        const SizedBox(width: 14),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Agro+',
                style: text.headlineMedium?.copyWith(
                  color: AppColors.surface,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.6,
                ),
              ),
              Text(
                'Del campo a tu mano',
                style: text.bodyMedium?.copyWith(
                  color: AppColors.surface.withValues(alpha: .9),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WelcomeEmblem extends StatelessWidget {
  const _WelcomeEmblem({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 62,
    child: switch (index) {
      0 => const AgroSprout(size: 62, onGreen: true),
      _ => CircleAvatar(
        backgroundColor: AppColors.surface.withValues(alpha: .16),
        child: Icon(
          index == 1 ? Icons.storefront_outlined : Icons.location_on_outlined,
          color: AppColors.primarySurface,
          size: 30,
        ),
      ),
    },
  );
}
