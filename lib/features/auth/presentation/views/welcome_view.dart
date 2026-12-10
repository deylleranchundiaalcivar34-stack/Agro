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
    duration: const Duration(milliseconds: 1300),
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
          Tween(begin: const Offset(0, .12), end: Offset.zero),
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
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: AppColors.background,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: Column(
              children: [
                SizedBox(
                  height: (constraints.maxHeight * .49).clamp(260.0, 430.0),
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
                                        tween: Tween(begin: .78, end: 1.025),
                                        weight: 80,
                                      ),
                                      TweenSequenceItem(
                                        tween: Tween(begin: 1.025, end: 1),
                                        weight: 20,
                                      ),
                                    ]),
                                  ),
                                  child: DecoratedBox(
                                    decoration: const BoxDecoration(
                                      color: AppColors.surface,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Image.asset(
                                        'assets/images/logotipo_transparente.png',
                                        width: 144,
                                        height: 144,
                                        cacheWidth:
                                            (144 *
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
                                    color: AppColors.surface,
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
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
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
                                    'Bienvenido a Agro+',
                                    textAlign: TextAlign.center,
                                    style: text.headlineSmall?.copyWith(
                                      color: AppColors.primaryDark,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Del campo a tu mano',
                                    textAlign: TextAlign.center,
                                    style: text.bodyLarge?.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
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
                                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                                    label: const Text('Acceso administrativo'),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(0, 48),
                                      foregroundColor: AppColors.textSecondary,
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
    );
  }
}

/// Dos curvas recuerdan lomas y surcos. Solo repinta durante la entrada.
class _WelcomeFields extends CustomPainter {
  _WelcomeFields(this.motion) : super(repaint: motion);
  final Animation<double> motion;

  @override
  void paint(Canvas canvas, Size size) {
    final reveal = const Interval(
      0,
      .60,
      curve: Curves.easeOutCubic,
    ).transform(motion.value);
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.background);
    canvas.save();
    canvas.clipPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, size.height * (.70 + .10 * reveal))
        ..quadraticBezierTo(
          size.width * .5,
          size.height * (.96 + .08 * reveal),
          0,
          size.height * (.70 + .10 * reveal),
        )
        ..close(),
    );
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.primary);
    final hill = Path()
      ..moveTo(-size.width * .1, size.height)
      ..lineTo(-size.width * .1, size.height * (.90 - .40 * reveal))
      ..cubicTo(
        size.width * .36,
        size.height * (-.12 + .25 * reveal),
        size.width * .65,
        size.height * (.58 - .20 * reveal),
        size.width * 1.1,
        size.height * (.28 + .30 * reveal),
      )
      ..lineTo(size.width * 1.1, size.height)
      ..close();
    canvas.drawPath(hill, Paint()..color = AppColors.primaryDark);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WelcomeFields oldDelegate) =>
      oldDelegate.motion != motion;
}
