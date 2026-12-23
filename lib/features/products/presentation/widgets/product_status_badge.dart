import 'package:flutter/material.dart';

import '../../../../core/widgets/agro_ui.dart';

/// Etiqueta compartida de fase y visibilidad con altura predecible.
class ProductStatusBadge extends StatelessWidget {
  const ProductStatusBadge(
    this.label, {
    super.key,
    this.muted = false,
    this.style,
    this.multiline = false,
  });
  final String label;
  final bool muted;
  final TextStyle? style;
  final bool multiline;
  @override
  Widget build(BuildContext context) => AgroTag(
    label,
    muted:
        muted || label.trim().toLowerCase().startsWith('canales alternativos'),
    style: style,
    multiline: multiline,
  );
}
