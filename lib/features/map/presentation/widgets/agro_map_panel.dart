import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_durations.dart';

/// Tres posiciones: indicador, compacto y 50%; el exceso se desplaza dentro.
class AgroMapPanel extends StatelessWidget {
  const AgroMapPanel({
    super.key,
    required this.controller,
    required this.title,
    required this.slivers,
    this.footer,
    this.initialExtent = .28,
  });
  final DraggableScrollableController controller;
  final String title;
  final List<Widget> slivers;
  final Widget? footer;
  final double initialExtent;
  static const maximum = .5;
  static double minimum(double height) => (48 / height).clamp(.05, maximum);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final min = minimum(bounds.maxHeight);
      final compact = (144 / bounds.maxHeight)
          .clamp(.28, maximum)
          .clamp(min, maximum);
      void toggle() {
        if (!controller.isAttached) return;
        FocusScope.of(context).unfocus();
        final current = controller.size;
        final next = current < compact - .02
            ? compact
            : current < maximum - .02
            ? maximum
            : min;
        final duration = AppDurations.resolve(
          context,
          const Duration(milliseconds: 220),
        );
        if (duration == Duration.zero) {
          controller.jumpTo(next);
        } else {
          controller.animateTo(
            next,
            duration: duration,
            curve: Curves.easeOutCubic,
          );
        }
      }

      return DraggableScrollableSheet(
        controller: controller,
        initialChildSize: initialExtent == .28
            ? compact
            : initialExtent.clamp(min, maximum),
        minChildSize: min,
        maxChildSize: maximum,
        snap: true,
        snapSizes: [if (compact > min && compact < maximum) compact],
        builder: (context, scroll) => Material(
          color: AppColors.surface,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: LayoutBuilder(
            builder: (context, panelBounds) {
              final minimized = panelBounds.maxHeight <= 48.5;
              final inlineFooter =
                  panelBounds.maxHeight < 144 ||
                  MediaQuery.textScalerOf(context).scale(16) > 24;
              return Column(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragUpdate: (d) {
                      if (controller.isAttached) {
                        controller.jumpTo(
                          (controller.size - d.delta.dy / bounds.maxHeight)
                              .clamp(min, maximum),
                        );
                      }
                    },
                    onVerticalDragEnd: (_) {
                      if (!controller.isAttached) return;
                      final sizes = [min, compact, maximum]
                        ..sort(
                          (a, b) => (a - controller.size).abs().compareTo(
                            (b - controller.size).abs(),
                          ),
                        );
                      final duration = AppDurations.resolve(
                        context,
                        const Duration(milliseconds: 180),
                      );
                      if (duration == Duration.zero) {
                        controller.jumpTo(sizes.first);
                      } else {
                        controller.animateTo(
                          sizes.first,
                          duration: duration,
                          curve: Curves.easeOutCubic,
                        );
                      }
                    },
                    child: Semantics(
                      button: true,
                      label: 'Desplegar o minimizar $title',
                      child: InkWell(
                        onTap: toggle,
                        child: SizedBox(
                          height: panelBounds.maxHeight.clamp(0, 48),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 34,
                                height: panelBounds.maxHeight.clamp(0, 4),
                                decoration: BoxDecoration(
                                  color: AppColors.divider,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              if (panelBounds.maxHeight >= 32)
                                const SizedBox(height: 4),
                              if (panelBounds.maxHeight >= 32)
                                Flexible(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: CustomScrollView(
                      controller: scroll,
                      slivers: [
                        ...slivers,
                        if (inlineFooter && footer != null)
                          SliverToBoxAdapter(child: footer),
                        const SliverToBoxAdapter(child: SizedBox(height: 8)),
                      ],
                    ),
                  ),
                  if (!minimized && !inlineFooter && footer != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: (panelBounds.maxHeight - 48).clamp(
                          0,
                          double.infinity,
                        ),
                      ),
                      child: SingleChildScrollView(child: footer!),
                    ),
                ],
              );
            },
          ),
        ),
      );
    },
  );
}
