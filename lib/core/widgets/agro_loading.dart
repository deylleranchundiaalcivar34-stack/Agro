import 'dart:async';

import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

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
    this.animate = false,
  });

  final String label;
  final String? title;
  final bool animate;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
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
          if (animate)
            AgroLoading(label)
          else
            Semantics(
              liveRegion: true,
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: AppColors.textSecondary),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Shows the current operation immediately and animates only if it stays busy.
class AgroLoading extends StatefulWidget {
  const AgroLoading(this.label, {super.key});

  final String label;

  @override
  State<AgroLoading> createState() => _AgroLoadingState();
}

class _AgroLoadingState extends State<AgroLoading>
    with SingleTickerProviderStateMixin {
  static const _motionDelay = Duration(milliseconds: 220);
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );
  late final _motion = _controller.drive(
    CurveTween(curve: Curves.easeInOutCubic).chain(Tween(begin: 1.0, end: 0.0)),
  );
  Timer? _motionTimer;
  bool _animate = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (_animate == animate) return;
    _animate = animate;
    if (animate) {
      _motionTimer = Timer(
        _motionDelay,
        () => _controller.repeat(reverse: true),
      );
    } else {
      _motionTimer?.cancel();
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _motionTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const mark = AgroSprout(size: 88);
    final sprout = _animate
        ? AnimatedBuilder(
            animation: _motion,
            builder: (_, child) =>
                AgroLift(progress: _motion.value, child: child!),
            child: RepaintBoundary(child: mark),
          )
        : mark;
    final label = Text(
      widget.label,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: AppColors.textSecondary),
    );
    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [sprout, const SizedBox(height: 16), label],
      ),
    );
  }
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
