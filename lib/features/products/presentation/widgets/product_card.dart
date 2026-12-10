// Tarjeta compacta del catalogo; solo presenta el lote y comunica su pulsacion al llamador.

import 'package:flutter/material.dart';

import 'product_status_badge.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/skeleton_block.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/product_inventory.dart';
import '../../../favorites/presentation/widgets/favorite_toggle_button.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';

/// Ordena portada, fase, nombre, cantidad, categoria y precio sin separadores flexibles.
class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.onTap,
    this.imageHeight = 170,
    this.showVisibility = false,
  });
  final AgriculturalProduct product;
  final VoidCallback onTap;
  final double imageHeight;
  // La gestion privada muestra Visible/Oculto; el catalogo conserva su etiqueta de fase.
  final bool showVisibility;

  // Elegir la portada por ancho disponible, tambien en Chrome con ventana estrecha.
  static double imageHeightFor(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 600 ? 160 : 136;

  // Un lote sin saldo sigue accesible desde la tarjeta y el detalle.
  static String _availability(AgriculturalProduct product) =>
      inventoryEnabled && product.availableQuantity == 0
      ? 'Agotado'
      : product.quantityWithUnit;

  // Compartir estilos entre la medicion y el dibujo evita reservar alturas arbitrarias.
  static TextStyle? _bodyStyle(TextTheme theme) =>
      theme.bodyMedium?.copyWith(fontSize: 12, height: 1.25);
  static TextStyle? _titleStyle(TextTheme theme) =>
      theme.titleMedium?.copyWith(fontSize: 14, height: 1.2);

  /// Calcula el espacio real del texto, incluida accesibilidad, sin estirar los detalles.
  static double heightFor(
    BuildContext context,
    AgriculturalProduct product, {
    required double width,
    required double imageHeight,
    bool showVisibility = false,
  }) {
    final theme = Theme.of(context).textTheme;
    final body = _bodyStyle(theme);
    final title = _titleStyle(theme);
    double textHeight(
      String text,
      TextStyle? style,
      int lines, {
      double inset = 0,
    }) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: lines,
        ellipsis: '…',
      )..layout(maxWidth: (width - 20 - inset).clamp(1, double.infinity));
      final height = painter.height;
      painter.dispose();
      return height;
    }

    // 20 de margen interior, 6 de la etiqueta y 20 de separacion entre secciones.
    var height =
        imageHeight +
        46 +
        textHeight(
          showVisibility
              ? product.visibilityLabel
              : product.isPublished
              ? product.phaseName
              : 'Oculto',
          body?.copyWith(fontWeight: FontWeight.w700),
          1,
          inset: 14,
        ) +
        textHeight(
          product.name,
          title?.copyWith(fontWeight: FontWeight.w700),
          2,
        ) +
        textHeight(_availability(product), body, 2) +
        textHeight(product.categoryName, body, 1) +
        textHeight(
          product.priceWithUnit,
          title?.copyWith(fontWeight: FontWeight.w800),
          2,
        );
    if (showVisibility) {
      height += 4 + textHeight(product.phaseName, body, 2);
    }
    if (product.harvestLabel != null) {
      height +=
          4 +
          textHeight(
            'Cosecha: ${product.harvestLabel}',
            body?.copyWith(fontSize: 11, height: 1.2),
            2,
          );
    }
    // Un pequeno margen absorbe diferencias de redondeo de los pixeles del navegador.
    return height.ceilToDouble() + 2;
  }

  @override
  Widget build(BuildContext context) {
    // Tipografia compacta con alturas de linea previsibles para el grid adaptable.
    final theme = Theme.of(context).textTheme;
    final bodyStyle = _bodyStyle(theme);
    final titleStyle = _titleStyle(theme);
    final isOwner = context.select<AuthViewModel, bool>(
      (auth) => auth.currentUser?.id == product.producerId,
    );
    return Material(
      elevation: 1,
      shadowColor: AppColors.divider,
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.divider),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Reservar la misma portada para imagenes, cargas e iconos sin fotografia.
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(17),
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: imageHeight,
                  child: ColoredBox(
                    color: AppColors.primarySurface,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        imagenProducto(product.imagenUrl, height: imageHeight),
                        if (!showVisibility && !isOwner)
                          Positioned(
                            top: 9,
                            right: 9,
                            child: Material(
                              color: AppColors.surface.withValues(alpha: .96),
                              shape: const CircleBorder(),
                              elevation: 2,
                              child: FavoriteToggleButton(
                                product: product,
                                compact: true,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              // Detalles agrupados con separacion fija para evitar grandes espacios en blanco.
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ProductStatusBadge(
                      showVisibility
                          ? product.visibilityLabel
                          : product.isPublished
                          ? product.phaseName
                          : 'Oculto',
                      muted: !product.isPublished,
                      style: bodyStyle,
                    ),
                    if (showVisibility) ...[
                      const SizedBox(height: 4),
                      Text(
                        product.phaseName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: bodyStyle,
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _availability(product),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: bodyStyle?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      product.categoryName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bodyStyle,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      product.priceWithUnit,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    // Conservar la cosecha como dato complementario cuando esta registrada.
                    if (product.harvestLabel != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Cosecha: ${product.harvestLabel}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: bodyStyle?.copyWith(fontSize: 11, height: 1.2),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Portada compartida por tarjeta y detalle, con estados de carga, ausencia y error.
Widget imagenProducto(String? imagenUrl, {double height = 100}) {
  if (imagenUrl == null || imagenUrl.trim().isEmpty) {
    return const Center(
      child: Icon(Icons.eco, color: AppColors.primary, size: 50),
    );
  }
  return CachedNetworkImage(
    imageUrl: imagenUrl,
    width: double.infinity,
    height: height,
    fit: BoxFit.cover,
    placeholder: (_, _) => const SkeletonBlock(),
    errorWidget: (context, url, error) => const Center(
      child: Icon(Icons.broken_image, color: AppColors.textSecondary),
    ),
  );
}
