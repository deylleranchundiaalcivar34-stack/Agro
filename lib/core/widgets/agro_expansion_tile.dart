import 'package:flutter/material.dart';

/// Abre una sección y mantiene sus controles visibles dentro del formulario.
class AgroExpansionTile extends StatefulWidget {
  const AgroExpansionTile({
    super.key,
    required this.title,
    this.subtitle,
    this.enabled = true,
    required this.children,
  });

  final Widget title;
  final Widget? subtitle;
  final bool enabled;
  final List<Widget> children;

  @override
  State<AgroExpansionTile> createState() => _AgroExpansionTileState();
}

class _AgroExpansionTileState extends State<AgroExpansionTile> {
  final _content = GlobalKey();
  bool _expanded = false;

  void _reveal(bool expanded) {
    _expanded = expanded;
    if (!expanded) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_expanded) return;
      final target = _content.currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(
        target,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: widget.title,
    subtitle: widget.subtitle,
    enabled: widget.enabled,
    tilePadding: EdgeInsets.zero,
    shape: const Border(),
    collapsedShape: const Border(),
    // La altura final debe estar disponible antes de ajustar la lectura.
    expansionAnimationStyle: AnimationStyle.noAnimation,
    onExpansionChanged: _reveal,
    children: [Column(key: _content, children: widget.children)],
  );
}
