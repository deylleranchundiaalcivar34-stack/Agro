import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_durations.dart';

/// Panel flotante: mínimo, compacto y contenido real hasta el 65%.
class AgroMapPanel extends StatefulWidget {
  const AgroMapPanel({
    super.key,
    required this.controller,
    required this.title,
    required this.slivers,
    this.subtitle,
    this.footer,
    this.persistentFooter,
    this.initialExtent = 0,
  });
  final DraggableScrollableController controller;
  final String title;
  final String? subtitle;
  final List<Widget> slivers;
  final Widget? footer;
  final Widget? persistentFooter;
  final double initialExtent;
  static const maximum = .65;
  static const inset = 12.0;
  static double minimum(double height) =>
      ((64 + inset) / height).clamp(.05, maximum);

  @override
  State<AgroMapPanel> createState() => _AgroMapPanelState();
}

class _AgroMapPanelState extends State<AgroMapPanel> {
  double _contentHeight = double.infinity;
  double? _pendingHeight;
  double _availableHeight = 1, _headerHeight = 64;
  final _footerKey = GlobalKey();
  double _footerHeight = 0;
  // La medición del contenido puede reconstruir el panel durante el gesto.
  double _dragStartY = 0, _dragLastY = 0, _dragStartExtent = 0;
  DraggableScrollableController get controller => widget.controller;
  String get title => widget.title;
  List<Widget> get slivers => widget.slivers;
  Widget? get footer => widget.footer;
  double get initialExtent => widget.initialExtent;
  static const maximum = AgroMapPanel.maximum;

  @override
  void didUpdateWidget(covariant AgroMapPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.slivers, widget.slivers) ||
        oldWidget.footer != widget.footer)
      _contentHeight = double.infinity;
  }

  void _measure(double height) {
    if (!mounted ||
        _pendingHeight != null ||
        (_contentHeight - height).abs() < 1)
      return;
    _pendingHeight = height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final next = _pendingHeight;
      _pendingHeight = null;
      if (mounted && next != null) {
        final limit =
            ((next + _headerHeight + _footerHeight + AgroMapPanel.inset) /
                    _availableHeight)
                .clamp(
                  ((_headerHeight + _footerHeight + AgroMapPanel.inset) /
                          _availableHeight)
                      .clamp(.05, maximum),
                  maximum,
                );
        // Contraer antes de reconstruir evita notificar controles hermanos durante layout.
        if (controller.isAttached && controller.size > limit)
          controller.jumpTo(limit);
        setState(() => _contentHeight = next);
      }
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final header = MediaQuery.textScalerOf(context).scale(16) > 24
          ? 80.0
          : 64.0;
      final footerHeight = widget.persistentFooter == null
          ? 0.0
          : _footerHeight.clamp(
              0.0,
              // Reserva acceso a los detalles incluso con texto ampliado.
              (bounds.maxHeight * maximum -
                      header -
                      AgroMapPanel.inset -
                      (bounds.maxHeight >= 400 ? 64 : 0))
                  .clamp(0.0, double.infinity),
            );
      if (widget.persistentFooter != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final box =
              _footerKey.currentContext?.findRenderObject() as RenderBox?;
          if (box != null &&
              box.hasSize &&
              (box.size.height - _footerHeight).abs() > 1) {
            setState(() => _footerHeight = box.size.height);
          }
        });
      }
      final min =
          ((header + footerHeight + AgroMapPanel.inset) / bounds.maxHeight)
              .clamp(.05, maximum);
      _availableHeight = bounds.maxHeight;
      _headerHeight = header;
      final maxExtent =
          ((_contentHeight + header + footerHeight + AgroMapPanel.inset) /
                  bounds.maxHeight)
              .clamp(min, maximum);
      final compact = (224 / bounds.maxHeight).clamp(min, maxExtent);
      void resize(bool expand) {
        if (!controller.isAttached) return;
        FocusScope.of(context).unfocus();
        final current = controller.size;
        final sizes = expand
            ? [min, compact, maxExtent]
            : [maxExtent, compact, min];
        final next = sizes.firstWhere(
          (size) => expand ? size > current + .02 : size < current - .02,
          orElse: () => expand ? maxExtent : min,
        );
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
            : initialExtent.clamp(min, maxExtent),
        minChildSize: min,
        maxChildSize: maxExtent,
        snap: true,
        snapAnimationDuration: MediaQuery.disableAnimationsOf(context)
            ? const Duration(milliseconds: 1)
            : const Duration(milliseconds: 220),
        snapSizes: [if (compact > min && compact < maxExtent) compact],
        builder: (context, scroll) => Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Material(
                elevation: 2,
                shadowColor: AppColors.primaryDark.withValues(alpha: .12),
                surfaceTintColor: Colors.transparent,
                color: AppColors.surface,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                  side: const BorderSide(color: AppColors.divider),
                ),
                child: LayoutBuilder(
                  builder: (context, panelBounds) {
                    return Column(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onVerticalDragStart: (details) {
                            FocusScope.of(context).unfocus();
                            _dragStartY = _dragLastY =
                                details.globalPosition.dy;
                            _dragStartExtent = controller.isAttached
                                ? controller.size
                                : compact;
                          },
                          onVerticalDragUpdate: (d) {
                            _dragLastY = d.globalPosition.dy;
                            if (controller.isAttached) {
                              controller.jumpTo(
                                (_dragStartExtent +
                                        (_dragStartY - _dragLastY) /
                                            bounds.maxHeight)
                                    .clamp(min, maxExtent),
                              );
                            }
                          },
                          onVerticalDragEnd: (details) {
                            if (!controller.isAttached) return;
                            if (details.velocity.pixelsPerSecond.dy.abs() >
                                250) {
                              resize(details.velocity.pixelsPerSecond.dy < 0);
                              return;
                            }
                            final sizes = [min, compact, maxExtent]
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
                          child: Focus(
                            onKeyEvent: (_, event) {
                              if (event is KeyDownEvent &&
                                  (event.logicalKey ==
                                          LogicalKeyboardKey.arrowUp ||
                                      event.logicalKey ==
                                          LogicalKeyboardKey.arrowDown)) {
                                resize(
                                  event.logicalKey ==
                                      LogicalKeyboardKey.arrowUp,
                                );
                                return KeyEventResult.handled;
                              }
                              return KeyEventResult.ignored;
                            },
                            child: Semantics(
                              container: true,
                              label: 'Desplegar o minimizar $title',
                              onIncrease: () => resize(true),
                              onDecrease: () => resize(false),
                              customSemanticsActions: {
                                const CustomSemanticsAction(
                                  label: 'Expandir panel',
                                ): () =>
                                    resize(true),
                                const CustomSemanticsAction(
                                  label: 'Contraer panel',
                                ): () =>
                                    resize(false),
                              },
                              child: SizedBox(
                                key: const Key('agro-map-panel-handle'),
                                height: panelBounds.maxHeight.clamp(0, header),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      width: 40,
                                      height: panelBounds.maxHeight.clamp(0, 4),
                                      decoration: BoxDecoration(
                                        color: AppColors.textHint,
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
                                    if (widget.subtitle != null &&
                                        panelBounds.maxHeight >= 48)
                                      Flexible(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                          ),
                                          child: Text(
                                            widget.subtitle!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color:
                                                      AppColors.textSecondary,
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
                        Expanded(
                          child: CustomScrollView(
                            controller: scroll,
                            cacheExtent: bounds.maxHeight * maximum,
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            slivers: [
                              ...slivers,
                              if (footer != null)
                                SliverToBoxAdapter(child: footer),
                              SliverLayoutBuilder(
                                builder: (_, constraints) {
                                  _measure(
                                    constraints.precedingScrollExtent + 16,
                                  );
                                  return const SliverToBoxAdapter(
                                    child: SizedBox(height: 16),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        if (widget.persistentFooter != null)
                          SizedBox(
                            height: footerHeight,
                            child: SingleChildScrollView(
                              reverse: true,
                              child: SizedBox(
                                key: _footerKey,
                                width: double.infinity,
                                child: widget.persistentFooter,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Acciones fuera del área desplazable, con la misma superficie del panel.
class AgroMapDock extends StatelessWidget {
  const AgroMapDock({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Material(
            color: AppColors.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: AppColors.divider),
            ),
            child: child,
          ),
        ),
      ),
    ),
  );
}

/// La altura adaptativa puede cambiar durante layout; los controles se recolocan después.
class AgroPanelControls extends StatefulWidget {
  const AgroPanelControls({
    super.key,
    required this.animation,
    required this.builder,
  });
  final DraggableScrollableController animation;
  final Widget Function(BuildContext, Widget?) builder;
  @override
  State<AgroPanelControls> createState() => _AgroPanelControlsState();
}

class _AgroPanelControlsState extends State<AgroPanelControls> {
  bool _queued = false;
  @override
  void initState() {
    super.initState();
    widget.animation.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant AgroPanelControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      oldWidget.animation.removeListener(_changed);
      widget.animation.addListener(_changed);
    }
  }

  void _changed() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_queued) return;
      _queued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _queued = false;
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.animation.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, null);
}
