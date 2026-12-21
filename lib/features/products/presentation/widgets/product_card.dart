// Tarjeta compacta del catalogo; solo presenta el lote y comunica su pulsacion al llamador.

import 'package:flutter/material.dart';

import 'product_status_badge.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/agro_image_source.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../../core/widgets/skeleton_block.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/organic_offer.dart';
import '../../data/models/product_inventory.dart';
import '../../data/models/product_quantity.dart';
import '../../data/models/publication_summary.dart';
import '../../../favorites/presentation/widgets/favorite_toggle_button.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';

/// Ordena portada, fase, nombre, cantidad, categoria y precio sin separadores flexibles.
class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.onTap,
    this.onEdit,
    this.imageHeight = 170,
    this.showVisibility = false,
    this.summary,
    this.summaryLoading = false,
    this.organicAvailability,
    this.onManageOrganic,
    this.onInventory,
    this.onProposal,
    this.onClassify,
  });
  final AgriculturalProduct product;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onInventory;
  final VoidCallback? onManageOrganic;
  final VoidCallback? onProposal;
  final VoidCallback? onClassify;
  final double imageHeight;
  // La tarjeta privada reúne fase, visibilidad y gestión en el mismo bloque.
  final bool showVisibility;
  final PublicationSummary? summary;
  final bool summaryLoading;
  final OrganicAvailability? organicAvailability;

  // Elegir la portada por ancho disponible, tambien en Chrome con ventana estrecha.
  static double imageHeightFor(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 600 ? 160 : 136;

  // Un lote sin saldo sigue accesible desde la tarjeta y el detalle.
  static String _availability(AgriculturalProduct product) =>
      inventoryEnabled &&
          !product.isPresale &&
          !product.isOrganic &&
          product.availableQuantity == 0
      ? 'Agotado'
      : product.quantityWithUnit;

  static String _phaseNotice(AgriculturalProduct product) {
    if (product.isPresale) {
      return 'Estimada: ${product.harvestLabel ?? 'por confirmar'}\nNo disponible aún';
    }
    if (product.isAlternativeChannels) return 'Otros usos por evaluar';
    if (product.isOrganic) return product.phaseNotice;
    return 'Cantidad publicada · Consultar disponibilidad';
  }

  // Compartir estilos entre la medicion y el dibujo evita reservar alturas arbitrarias.
  static TextStyle? _bodyStyle(TextTheme theme) =>
      theme.bodyMedium?.copyWith(fontSize: 12, height: 1.25);
  static TextStyle? _titleStyle(TextTheme theme) =>
      theme.titleMedium?.copyWith(fontSize: 14, height: 1.2);

  // El significado de la cantidad depende de la fase y del dato verificado.
  static List<String> _publicationFacts(
    AgriculturalProduct product,
    PublicationSummary? summary,
    bool loading, {
    OrganicAvailability? organicAvailability,
  }) {
    if (product.isPresale) {
      return [
        'Cosecha estimada: ${product.quantityWithUnit}',
        if (product.harvestLabel case final date?) 'Fecha estimada: $date',
        'Requiere confirmar la cosecha; no disponible de inmediato.',
      ];
    }
    final unit = summary?.unit ?? product.unit;
    String quantity(double value) => unit == null
        ? '${ProductQuantity.format(value)} (unidad sin registrar)'
        : '${ProductQuantity.format(value)} ${unit.symbol}';
    if (product.isOrganic) {
      if (organicAvailability != null) {
        return [
          organicAvailability.requiresReconciliation
              ? 'No comercializable · Sin acreditar'
              : 'Disponible orgánico: ${organicAvailability.availableWithUnit}',
          organicAvailability.visible
              ? 'Oferta orgánica activa'
              : organicAvailability.active
              ? 'Oferta orgánica pausada'
              : 'Oferta privada',
          ?organicAvailability.reasonLabel,
        ];
      }
      return [
        'No comercializable: '
            '${quantity(summary?.organicQuantity ?? product.availableQuantity)}',
        if (summary?.organicOfferActive case final active?)
          active ? 'Oferta orgánica activa' : 'Oferta orgánica retirada',
      ];
    }
    if (!product.isDirectSale && !product.isAlternativeChannels) {
      return ['Cantidad registrada: ${product.quantityWithUnit}'];
    }
    final unavailable = loading ? 'Consultando…' : 'No disponible';
    String stock(double? value) =>
        value == null ? unavailable : quantity(value);
    return [
      'Disponible: ${stock(summary?.available)}',
      'Reservado: ${stock(summary?.reserved)}',
      'Pedidos activos: ${summary?.activeOrders ?? unavailable}',
      if (!loading && summary?.available == null)
        'Cantidad registrada: ${product.quantityWithUnit}',
    ];
  }

  static String _publicationStatus(AgriculturalProduct product) =>
      '${product.phaseName} · ${product.isPublished ? 'Visible' : 'Oculta'}';

  static double _actionHeight(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(30) + 16)
          .clamp(48, double.infinity)
          .toDouble();

  /// Calcula el espacio real del texto, incluida accesibilidad, sin estirar los detalles.
  static double heightFor(
    BuildContext context,
    AgriculturalProduct product, {
    required double width,
    required double imageHeight,
    bool showVisibility = false,
    PublicationSummary? summary,
    bool summaryLoading = false,
    OrganicAvailability? organicAvailability,
  }) {
    final theme = Theme.of(context).textTheme;
    final body = _bodyStyle(theme);
    final title = _titleStyle(theme);
    double textHeight(
      String text,
      TextStyle? style,
      int? lines, {
      double inset = 0,
    }) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: lines,
        ellipsis: lines == null ? null : '…',
      )..layout(maxWidth: (width - 20 - inset).clamp(1, double.infinity));
      final height = painter.height;
      painter.dispose();
      return height;
    }

    if (showVisibility) {
      final facts = _publicationFacts(
        product,
        summary,
        summaryLoading,
        organicAvailability: organicAvailability,
      );
      return (imageHeight +
                  20 +
                  6 +
                  textHeight(
                    _publicationStatus(product),
                    body?.copyWith(fontWeight: FontWeight.w700),
                    null,
                    inset: 14,
                  ) +
                  6 +
                  textHeight(
                    product.name,
                    title?.copyWith(fontWeight: FontWeight.w700),
                    2,
                  ) +
                  4 +
                  facts.fold(
                    0.0,
                    (height, fact) => height + textHeight(fact, body, null) + 2,
                  ) +
                  4 +
                  textHeight(product.categoryName, body, 1) +
                  (product.isOrganic
                      ? 0
                      : 6 +
                            textHeight(
                              product.priceWithUnit,
                              title?.copyWith(fontWeight: FontWeight.w800),
                              2,
                            )) +
                  8 +
                  _actionHeight(context))
              .ceilToDouble() +
          2;
    }

    // 20 de margen interior, 6 de la etiqueta y 20 de separacion entre secciones.
    var height =
        imageHeight +
        46 +
        textHeight(
          product.phaseName,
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
        (product.isOrganic
            ? 0
            : textHeight(
                product.priceWithUnit,
                title?.copyWith(fontWeight: FontWeight.w800),
                2,
              )) +
        4 +
        textHeight(
          _phaseNotice(product),
          body?.copyWith(fontSize: 11, height: 1.2),
          null,
        );
    // Un pequeno margen absorbe diferencias de redondeo de los pixeles del navegador.
    return height.ceilToDouble() + 2;
  }

  @override
  Widget build(BuildContext context) {
    if (showVisibility) return _buildPublication(context);
    // Tipografia compacta con alturas de linea previsibles para el grid adaptable.
    final theme = Theme.of(context).textTheme;
    final bodyStyle = _bodyStyle(theme);
    final titleStyle = _titleStyle(theme);
    final isOwner = context.select<AuthViewModel, bool>(
      (auth) => auth.currentUser?.id == product.producerId,
    );
    return Material(
      color: AppColors.surface,
      borderRadius: AgroUi.corners,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: AgroUi.corners,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: AgroUi.corners,
            border: Border.all(color: AppColors.divider),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Reservar la misma portada para imagenes, cargas e iconos sin fotografia.
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AgroUi.radius - 1),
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
                        if ((isOwner && onEdit != null) || !isOwner)
                          PositionedDirectional(
                            top: 8,
                            end: 8,
                            child: Material(
                              color: AppColors.surface.withValues(alpha: .96),
                              shape: const CircleBorder(),
                              elevation: 2,
                              child: isOwner
                                  ? IconButton(
                                      tooltip: 'Editar ${product.name}',
                                      onPressed: onEdit,
                                      constraints:
                                          const BoxConstraints.tightFor(
                                            width: 48,
                                            height: 48,
                                          ),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        color: AppColors.primaryDark,
                                      ),
                                    )
                                  : FavoriteToggleButton(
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
                      product.phaseName,
                      muted: !product.isPublished,
                      style: bodyStyle,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Semantics(
                      label:
                          '${product.publicQuantityLabel}: ${_availability(product)}',
                      excludeSemantics: true,
                      child: Text(
                        _availability(product),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: bodyStyle?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      product.categoryName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bodyStyle,
                    ),
                    if (!product.isOrganic) ...[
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
                    ],
                    const SizedBox(height: 4),
                    Text(
                      _phaseNotice(product),
                      style: bodyStyle?.copyWith(fontSize: 11, height: 1.2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // La tarjeta del propietario usa una sola entrada al detalle y reúne los
  // accesos secundarios a pantallas ya existentes.
  Widget _buildPublication(BuildContext context) {
    final canManage =
        onEdit != null &&
        context.select<AuthViewModel, bool>(
          (auth) =>
              auth.currentUser?.id == product.producerId &&
              auth.selectedRole == UserRole.producer &&
              !auth.isAdminProducerMode,
        );
    final theme = Theme.of(context).textTheme;
    final body = _bodyStyle(theme);
    final title = _titleStyle(theme);
    return AgroPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            height: imageHeight,
            // La acción sobre la portada conserva la altura medida de la tarjeta.
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: AppColors.primarySurface,
                  child: imagenProducto(product.imagenUrl, height: imageHeight),
                ),
                if (canManage && onProposal != null)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Material(
                      color: AppColors.primaryDark,
                      child: InkWell(
                        onTap: onProposal,
                        child: const SizedBox(
                          width: double.infinity,
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 10,
                            ),
                            child: Text(
                              'Revisar propuesta',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ProductStatusBadge(
                  _publicationStatus(product),
                  muted: !product.isPublished,
                  style: body,
                  multiline: true,
                ),
                const SizedBox(height: 6),
                Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: title?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                for (final fact in _publicationFacts(
                  product,
                  summary,
                  summaryLoading,
                  organicAvailability: organicAvailability,
                ))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      fact,
                      style: body?.copyWith(color: AppColors.textSecondary),
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  product.categoryName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: body,
                ),
                if (!product.isOrganic) ...[
                  const SizedBox(height: 6),
                  Text(
                    product.priceWithUnit,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: title?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                SizedBox(
                  height: _actionHeight(context),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: onTap,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 8,
                            ),
                            textStyle: body?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: Text(
                            canManage ? 'Gestionar' : 'Ver detalle',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      if (canManage)
                        PopupMenuButton<VoidCallback>(
                          tooltip: 'Más acciones para ${product.name}',
                          onSelected: (action) => action(),
                          itemBuilder: (context) => [
                            PopupMenuItem(
                              value: onEdit,
                              child: const Text('Editar publicación'),
                            ),
                            if (onClassify != null && !product.isOrganic)
                              PopupMenuItem(
                                value: onClassify,
                                child: const Text('Clasificar tipo agrícola'),
                              ),
                            if (onInventory != null)
                              PopupMenuItem(
                                value: onInventory,
                                child: const Text('Gestionar inventario'),
                              ),
                            if (onManageOrganic != null && product.isOrganic)
                              PopupMenuItem(
                                value: onManageOrganic,
                                child: const Text('Gestionar oferta orgánica'),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Portada compartida por tarjeta y detalle, con estados de carga, ausencia y error.
Widget imagenProducto(String? imagenUrl, {double height = 100}) {
  if (imagenUrl == null || imagenUrl.trim().isEmpty) {
    return const Center(
      child: Icon(Icons.eco, color: AppColors.primary, size: 32),
    );
  }
  return LayoutBuilder(
    builder: (context, constraints) {
      final pixels = AgroImageSource.pixels(
        constraints.hasBoundedWidth ? constraints.maxWidth : 360,
        MediaQuery.devicePixelRatioOf(context),
      );
      return CachedNetworkImage(
        imageUrl: AgroImageSource.thumbnail(imagenUrl, pixels),
        width: double.infinity,
        height: height,
        fit: BoxFit.cover,
        memCacheWidth: pixels.clamp(1, 1024),
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        placeholder: (_, _) => const SkeletonBlock(),
        errorWidget: (context, url, error) => const Center(
          child: Icon(Icons.broken_image, color: AppColors.textSecondary),
        ),
      );
    },
  );
}
