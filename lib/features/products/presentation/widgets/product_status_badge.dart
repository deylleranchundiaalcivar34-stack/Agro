import 'package:flutter/material.dart';

import '../../../../core/widgets/agro_ui.dart';

/// Etiqueta compartida de fase y visibilidad con altura predecible.
class ProductStatusBadge extends StatelessWidget {
  const ProductStatusBadge(
    this.label, {
    super.key,
    this.muted = false,
    this.style,
  });
  final String label;
  final bool muted;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) =>
      AgroTag(label, muted: muted, style: style);
}
