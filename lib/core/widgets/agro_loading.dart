import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import 'agro_brand_loading.dart';

/// The same field illustration is used on welcome and while data is loading.
class AgroSprout extends StatelessWidget {
  const AgroSprout({super.key, required this.size, this.onGreen = false});

  final double size;
  final bool onGreen;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _SproutPainter(onGreen: onGreen)),
    ),
  );
}

/// Moves the emblem without changing the space reserved for it.
class AgroLift extends StatelessWidget {
  const AgroLift({super.key, required this.progress, required this.child});

  final double progress;
  final Widget child;

  @override
  Widget build(BuildContext context) => FractionalTranslation(
    translation: Offset(0, 0.28 * (1 - progress)),
    child: Transform.scale(scale: 0.68 + 0.32 * progress, child: child),
  );
}

/// Occupies the content area of a module while its first view is loading.
class AgroModuleLoading extends StatelessWidget {
  const AgroModuleLoading(
    this.label, {
    super.key,
    this.title,
    this.animate = true,
    this.compact = false,
  });

  final String label;
  final String? title;
  final bool animate;
  final bool compact;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title case final heading?) ...[
                Text(
                  heading,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 20),
              ],
              TickerMode(
                enabled: animate,
                child: AgroBrandLoading(label, compact: compact),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Mantiene la API existente y utiliza el indicador de marca compartido.
class AgroLoading extends StatelessWidget {
  const AgroLoading(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => AgroBrandLoading(label);
}

class _SproutPainter extends CustomPainter {
  const _SproutPainter({required this.onGreen});

  final bool onGreen;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final strong = onGreen ? AppColors.surface : AppColors.primaryDark;
    final soft = onGreen ? const Color(0xFFB7E2A5) : AppColors.primaryLight;
    final paint = Paint()
      ..color = onGreen
          ? AppColors.surface.withValues(alpha: .16)
          : AppColors.primarySurface;
    canvas.drawCircle(const Offset(50, 50), 50, paint);

    paint.color = strong;
    canvas.drawPath(
      Path()
        ..moveTo(51, 50)
        ..cubicTo(49, 34, 62, 23, 78, 23)
        ..cubicTo(79, 40, 67, 52, 51, 50)
        ..close(),
      paint,
    );
    paint.color = soft;
    canvas.drawPath(
      Path()
        ..moveTo(49, 55)
        ..cubicTo(34, 55, 24, 44, 24, 32)
        ..cubicTo(40, 31, 50, 41, 49, 55)
        ..close(),
      paint,
    );

    paint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.5
      ..color = strong;
    canvas.drawPath(
      Path()
        ..moveTo(50, 67)
        ..quadraticBezierTo(49, 54, 57, 44),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(20, 72)
        ..quadraticBezierTo(50, 61, 80, 72),
      paint,
    );
    paint.color = soft;
    canvas.drawPath(
      Path()
        ..moveTo(28, 80)
        ..quadraticBezierTo(50, 72, 72, 80),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SproutPainter oldDelegate) =>
      oldDelegate.onGreen != onGreen;
}
