import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';

/// Movimiento circular inspirado conceptualmente en red_dot_splash_animation.
/// Implementacion propia: el repositorio de referencia no declara licencia.
class WelcomeView extends StatefulWidget {
  const WelcomeView({super.key});
  @override
  State<WelcomeView> createState() => _WelcomeViewState();
}

class _WelcomeViewState extends State<WelcomeView>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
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

  Animation<double> _phase(double a, double b) => _motion.drive(
    CurveTween(curve: Interval(a, b, curve: Curves.easeInOutCubic)),
  );

  Widget _reveal(String key, double a, double b, Widget child) =>
      AnimatedBuilder(
        key: ValueKey(key),
        animation: _motion,
        child: child,
        builder: (_, child) {
          final p = _phase(a, b).value;
          return ClipRect(
            child: Transform.translate(
              offset: Offset(0, (1 - p) * 48),
              child: child,
            ),
          );
        },
      );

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
          builder: (context, bounds) {
            return Stack(
              fit: StackFit.expand,
              children: [
                SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: bounds.maxHeight),
                    child: SafeArea(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 32,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Center(
                                  child: ScaleTransition(
                                    scale: _phase(
                                      .40,
                                      .75,
                                    ).drive(Tween(begin: .55, end: 1)),
                                    child: Image.asset(
                                      'assets/images/logotipo_transparente.png',
                                      width: 184,
                                      height: 184,
                                      cacheWidth:
                                          (184 *
                                                  MediaQuery.devicePixelRatioOf(
                                                    context,
                                                  ))
                                              .ceil(),
                                      semanticLabel: 'Logo de Agro+',
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                _reveal(
                                  'welcome-name',
                                  .48,
                                  .80,
                                  Text(
                                    'Agro+',
                                    textAlign: TextAlign.center,
                                    style: text.headlineLarge?.copyWith(
                                      color: AppColors.primaryDark,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                _reveal(
                                  'welcome-copy',
                                  .56,
                                  .90,
                                  Column(
                                    children: [
                                      Text(
                                        'Del campo a tu mano',
                                        textAlign: TextAlign.center,
                                        style: text.titleLarge?.copyWith(
                                          color: AppColors.primaryDark,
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
                                const SizedBox(height: 32),
                                // Acciones siempre activas; la revelacion no bloquea los eventos.
                                FilledButton(
                                  onPressed: () =>
                                      context.push(AppRoutes.login),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 54),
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
                                    minimumSize: const Size(0, 54),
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
                        ),
                      ),
                    ),
                  ),
                ),
                // Capa circular de revelacion: no intercepta ni excluye las acciones.
                Positioned.fill(
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          key: const ValueKey('welcome-circle'),
                          painter: WelcomeCirclePainter(_motion),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Punto que se desplaza, llena la pantalla y abre un iris hacia el contenido.
/// El radio deriva de la diagonal: tambien cubre tabletas y pantallas apaisadas.
class WelcomeCirclePainter extends CustomPainter {
  WelcomeCirclePainter(this.motion) : super(repaint: motion);
  final Animation<double> motion;
  double _part(double a, double b) =>
      Interval(a, b, curve: Curves.easeInOutCubic).transform(motion.value);

  @override
  void paint(Canvas canvas, Size size) {
    if (motion.value >= 1) return;
    final center = Offset(size.width / 2, size.height / 2);
    final travel = _part(0, .28);
    final dot = Offset(
      center.dx - 70 * (1 - travel),
      center.dy + 90 * (1 - travel),
    );
    final cover = math.sqrt(
      size.width * size.width + size.height * size.height,
    );
    final radius = 12 + (cover - 12) * _part(.24, .55);
    final iris = cover * _part(.50, 1);
    final paint = Paint()..color = AppColors.primary;
    if (motion.value < .50) {
      // Evita mostrar el contenido antes de que llegue la expansion circular.
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = AppColors.background,
      );
      canvas.drawCircle(dot, radius, paint);
      canvas.drawCircle(
        dot,
        12 * (1 - travel),
        Paint()..color = AppColors.primaryDark,
      );
    } else {
      final outer = Path()..addRect(Offset.zero & size);
      final hole = Path()
        ..addOval(Rect.fromCircle(center: center, radius: iris));
      canvas.drawPath(
        Path.combine(PathOperation.difference, outer, hole),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant WelcomeCirclePainter oldDelegate) =>
      oldDelegate.motion != motion;
}
