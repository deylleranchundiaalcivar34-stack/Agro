import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';

/// Bienvenida sin sesión. El arranque y la recuperación de sesión son independientes.
class WelcomeView extends StatefulWidget {
  const WelcomeView({super.key});

  @override
  State<WelcomeView> createState() => _WelcomeViewState();
}

class _WelcomeViewState extends State<WelcomeView>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else if (!_started) {
      _motion.forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  Animation<double> _phase(double start, double end) => _motion.drive(
    CurveTween(curve: Interval(start, end, curve: Curves.easeOutCubic)),
  );

  Widget _enter({
    required String name,
    required double start,
    required double end,
    required Widget child,
    double initialOpacity = 0,
  }) {
    final phase = _phase(start, end);
    return FadeTransition(
      key: ValueKey(name),
      // Las acciones permanecen visibles, accesibles y utilizables desde el inicio.
      alwaysIncludeSemantics: true,
      opacity: phase.drive(Tween(begin: initialOpacity, end: 1)),
      child: SlideTransition(
        position: phase.drive(
          Tween(
            begin: name == 'welcome-actions'
                ? Offset.zero
                : const Offset(0, .24),
            end: Offset.zero,
          ),
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: AppColors.background,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    height:
                        (constraints.maxHeight * .40).clamp(280.0, 340.0) +
                        (MediaQuery.textScalerOf(context).scale(40) - 40).clamp(
                          0.0,
                          120.0,
                        ),
                    width: double.infinity,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(
                          child: CustomPaint(
                            key: const ValueKey('welcome-fields'),
                            painter: _WelcomeFields(_motion),
                          ),
                        ),
                        SafeArea(
                          bottom: false,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _enter(
                                  name: 'welcome-logo',
                                  start: .05,
                                  end: .60,
                                  child: ScaleTransition(
                                    scale: _phase(.05, .60).drive(
                                      TweenSequence<double>([
                                        TweenSequenceItem(
                                          tween: Tween(begin: .64, end: 1.025),
                                          weight: 80,
                                        ),
                                        TweenSequenceItem(
                                          tween: Tween(begin: 1.025, end: 1),
                                          weight: 20,
                                        ),
                                      ]),
                                    ),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: AppColors.surface,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppColors.primarySurface,
                                          width: 2,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: AppColors.primaryDark
                                                .withValues(alpha: .12),
                                            blurRadius: 32,
                                            offset: const Offset(0, 16),
                                          ),
                                        ],
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Image.asset(
                                          'assets/images/logotipo_transparente.png',
                                          width: 176,
                                          height: 176,
                                          cacheWidth:
                                              (176 *
                                                      MediaQuery.devicePixelRatioOf(
                                                        context,
                                                      ))
                                                  .ceil(),
                                          fit: BoxFit.contain,
                                          semanticLabel: 'Logo de Agro+',
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                _enter(
                                  name: 'welcome-name',
                                  start: .28,
                                  end: .70,
                                  child: Text(
                                    'Agro+',
                                    maxLines: 1,
                                    style: text.headlineLarge?.copyWith(
                                      color: AppColors.primaryDark,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _enter(
                                name: 'welcome-copy',
                                start: .40,
                                end: .82,
                                child: Column(
                                  children: [
                                    Text(
                                      'Del campo a tu mano',
                                      textAlign: TextAlign.center,
                                      style: text.headlineSmall?.copyWith(
                                        color: AppColors.primaryDark,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 8),

                                    Text(
                                      'Publica tus cosechas y conecta con compradores.',
                                      textAlign: TextAlign.center,
                                      style: text.bodyMedium?.copyWith(
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 24),
                              _enter(
                                name: 'welcome-actions',
                                start: .58,
                                end: 1,
                                initialOpacity: .65,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    FilledButton(
                                      onPressed: () =>
                                          context.push(AppRoutes.login),
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(0, 52),
                                        backgroundColor: AppColors.primary,
                                        foregroundColor: AppColors.surface,
                                      ),
                                      child: const Text('Iniciar sesión'),
                                    ),
                                    const SizedBox(height: 12),
                                    OutlinedButton(
                                      onPressed: () =>
                                          context.push(AppRoutes.register),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 52),
                                        foregroundColor: AppColors.primaryDark,
                                        side: const BorderSide(
                                          color: AppColors.primary,
                                        ),
                                      ),
                                      child: const Text('Crear cuenta'),
                                    ),
                                    const SizedBox(height: 8),
                                    TextButton.icon(
                                      onPressed: () => context.push(
                                        '${AppRoutes.login}?mode=admin',
                                      ),
                                      icon: const Icon(
                                        Icons.admin_panel_settings_outlined,
                                        size: 20,
                                      ),
                                      label: const Text(
                                        'Acceso administrativo',
                                      ),
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(0, 48),
                                        foregroundColor:
                                            AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paisaje abstracto que revela hojas y surcos en capas.
class _WelcomeFields extends CustomPainter {
  _WelcomeFields(this.motion) : super(repaint: motion);
  final Animation<double> motion;
  @override
  void paint(Canvas canvas, Size size) {
    final p = const Interval(
      0,
      .72,
      curve: Curves.easeOutCubic,
    ).transform(motion.value);
    final w = size.width, h = size.height;
    canvas.save();
    canvas.translate(w / 2, h * .46);
    canvas.scale(.65 + .35 * p);
    canvas.drawCircle(
      Offset.zero,
      h * .44,
      Paint()
        ..shader = RadialGradient(
          colors: [AppColors.primarySurface, AppColors.background],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: h * .44)),
    );
    canvas.restore();
    for (final side in [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(w * .5 + side * (w * .30 + (1 - p) * 80), h * .54);
      canvas.rotate(side * -.45);
      final leaf = Path()
        ..moveTo(0, 32)
        ..quadraticBezierTo(-55, -12, 0, -76)
        ..quadraticBezierTo(55, -12, 0, 32)
        ..close();
      canvas.drawPath(
        leaf,
        Paint()..color = AppColors.primaryLight.withValues(alpha: .16 * p),
      );
      canvas.restore();
    }
    for (var i = 0; i < 3; i++) {
      final t = Interval(
        i * .08,
        .76 + i * .10,
        curve: Curves.easeOutCubic,
      ).transform(motion.value);
      final y = h * (.79 + i * .055) + (1 - t) * h * .48;
      final field = Path()
        ..moveTo(-20, y + 18)
        ..cubicTo(w * .25, y - 42, w * .55, y + 54, w + 20, y - 10)
        ..lineTo(w + 20, h + 20)
        ..lineTo(-20, h + 20)
        ..close();
      canvas.drawPath(
        field,
        Paint()
          ..color = [
            AppColors.primarySurface,
            AppColors.primaryLight.withValues(alpha: .22),
            AppColors.primary.withValues(alpha: .22),
          ][i],
      );
      final furrow = Path()
        ..moveTo(-20, y + 27)
        ..cubicTo(w * .25, y - 33, w * .55, y + 63, w + 20, y - 1);
      canvas.drawPath(
        furrow,
        Paint()
          ..color = AppColors.surface.withValues(alpha: .8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WelcomeFields oldDelegate) =>
      oldDelegate.motion != motion;
}
