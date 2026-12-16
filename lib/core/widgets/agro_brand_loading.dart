import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

/// Emblema original compartido por el arranque y las cargas de módulos.
class AgroBrandMark extends StatefulWidget {
  const AgroBrandMark({super.key, required this.size});
  final double size;
  @override
  State<AgroBrandMark> createState() => _AgroBrandMarkState();
}

class _AgroBrandMarkState extends State<AgroBrandMark>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _motion.stop();
      _motion.value = 1;
    } else if (!_motion.isAnimating) {
      _motion.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _motion,
      child: Image.asset(
        'assets/images/logotipo_transparente.png',
        width: widget.size,
        height: widget.size,
        cacheWidth: (widget.size * MediaQuery.devicePixelRatioOf(context))
            .ceil(),
        fit: BoxFit.contain,
        semanticLabel: 'Logotipo de Agro+',
      ),
      builder: (context, child) => Transform.scale(
        scale: .98 + .02 * Curves.easeInOut.transform(_motion.value),
        child: Opacity(opacity: .90 + .10 * _motion.value, child: child),
      ),
    ),
  );
}

class AgroBrandProgress extends StatelessWidget {
  const AgroBrandProgress({super.key, this.width = 160});
  final double width;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: LinearProgressIndicator(
      value:
          MediaQuery.disableAnimationsOf(context) ||
              !TickerMode.valuesOf(context).enabled
          ? .5
          : null,
      color: AppColors.primary,
      backgroundColor: AppColors.primarySurface,
      borderRadius: BorderRadius.circular(8),
    ),
  );
}

class AgroBrandLoading extends StatelessWidget {
  const AgroBrandLoading(this.label, {super.key, this.compact = false});
  final String label;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      textAlign: compact ? TextAlign.start : TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: AppColors.textSecondary),
    );
    return Semantics(
      liveRegion: true,
      container: true,
      child: compact
          ? Row(
              children: [
                const AgroBrandMark(size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      text,
                      const SizedBox(height: 8),
                      const AgroBrandProgress(),
                    ],
                  ),
                ),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AgroBrandMark(size: 88),
                const SizedBox(height: 16),
                text,
                const SizedBox(height: 20),
                const AgroBrandProgress(),
              ],
            ),
    );
  }
}
