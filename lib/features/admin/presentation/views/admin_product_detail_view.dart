import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/agro_image_source.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../../products/presentation/widgets/product_photo_gallery.dart';
import '../../../profile/presentation/widgets/public_profile_avatar.dart';
import '../../data/models/admin_product.dart';
import '../viewmodels/admin_commercial_rules_viewmodel.dart';
import 'admin_commercial_rules_view.dart';

Uri? _securePhotoUri(String? url) {
  final uri = Uri.tryParse(url ?? '');
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
      ? uri
      : null;
}

/// Fotografía segura con alternativa para registros sin imagen.
class AdminProductImage extends StatelessWidget {
  const AdminProductImage({
    super.key,
    this.url,
    this.width = 68,
    this.height = 68,
  });
  final String? url;
  final double width, height;
  @override
  Widget build(BuildContext context) {
    final uri = _securePhotoUri(url);
    final fallback = Container(
      width: width,
      height: height,
      color: AppColors.primarySurface,
      child: const Icon(Icons.image_outlined, color: AppColors.primaryDark),
    );
    if (uri == null) {
      return fallback;
    }
    final pixels = AgroImageSource.pixels(
      width,
      MediaQuery.devicePixelRatioOf(context),
    );
    return CachedNetworkImage(
      imageUrl: AgroImageSource.thumbnail(uri.toString(), pixels),
      width: width,
      height: height,
      fit: BoxFit.cover,
      memCacheWidth: pixels,
      placeholder: (_, _) => fallback,
      errorWidget: (_, _, _) => fallback,
    );
  }
}

/// Presenta los datos autorizados de la publicación.
class AdminProductDetailView extends StatelessWidget {
  const AdminProductDetailView({
    super.key,
    required this.product,
    this.categoryId,
    this.rulesViewModel,
    this.rulesEnabled,
    this.typesEnabled,
  });

  final AdminProduct product;
  final int? categoryId;
  final AdminCommercialRulesViewModel? rulesViewModel;
  final bool? rulesEnabled;
  final bool? typesEnabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unit = product.unit?.trim();
    final producer = product.producer.trim();
    final category = product.category.isEmpty
        ? 'Sin categoría'
        : product.category;
    final phase = product.phase.isEmpty ? 'Fase sin registrar' : product.phase;
    final description = product.description?.trim();
    final price = product.organic ? null : product.price;
    final quantity = product.quantity;
    final metrics = [
      if (price != null)
        _PublicationMetric(
          label: 'Precio',
          value: '\$${price.toStringAsFixed(2)}',
          unit: unit?.isNotEmpty == true ? 'por $unit' : null,
          icon: Icons.sell_outlined,
        ),
      _PublicationMetric(
        label: 'Cantidad disponible',
        value: quantity == null
            ? 'No disponible'
            : quantity.toString().replaceFirst(RegExp(r'\.0$'), ''),
        unit: quantity != null && unit?.isNotEmpty == true ? unit : null,
        icon: Icons.inventory_2_outlined,
      ),
    ];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AgroPageAppBar(
        title: 'Detalle de publicación',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 704),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ProductPhotoGallery(
                  images: product.photos
                      .where((url) => _securePhotoUri(url) != null)
                      .toList(),
                ),
                const SizedBox(height: 16),
                Semantics(
                  header: true,
                  child: Text(
                    product.name,
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  category,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AgroTag(phase, multiline: true),
                    AgroTag(
                      product.visibility,
                      muted: product.visible != true,
                      multiline: true,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final minTwoColumnWidth =
                        2 * MediaQuery.textScalerOf(context).scale(144) + 8;
                    if (metrics.length == 2 &&
                        constraints.maxWidth >= minTwoColumnWidth) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: metrics.first),
                          const SizedBox(width: 8),
                          Expanded(child: metrics.last),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: metrics,
                    );
                  },
                ),
                const SizedBox(height: 16),
                _DetailSection(
                  title: 'Información del producto',
                  icon: Icons.spa_outlined,
                  children: [
                    _DetailValue('Categoría', category),
                    if (product.harvest case final harvest?)
                      _DetailValue(
                        'Fecha estimada de cosecha',
                        _formatDate(harvest),
                      ),
                    if (description != null && description.isNotEmpty)
                      _DetailValue('Descripción', description),
                  ],
                ),
                const SizedBox(height: 8),
                _DetailSection(
                  title: 'Productor responsable',
                  icon: Icons.person_outline,
                  children: [
                    Row(
                      children: [
                        if (producer.isNotEmpty) ...[
                          PublicProfileAvatar(
                            radius: 20,
                            initial: producer.characters.first,
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Text(
                            producer.isEmpty ? 'No disponible' : producer,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _DetailSection(
                  title: 'Información administrativa',
                  icon: Icons.assignment_outlined,
                  children: [
                    if (product.registered case final registered?)
                      _DetailValue(
                        'Fecha de registro',
                        _formatDate(registered.toLocal()),
                      ),
                    _DetailValue('Fase comercial', phase),
                    _DetailValue('Visibilidad', product.visibility),
                    if (product.organic)
                      const Text('Publicación fuera del catálogo de ventas.'),
                  ],
                ),
                const SizedBox(height: 8),
                AdminProductRulesSection(
                  product: product,
                  categoryId: categoryId ?? product.categoryId,
                  viewModel: rulesViewModel,
                  enabled: rulesEnabled,
                  typesEnabled: typesEnabled,
                ),
                if (product.organic) ...[
                  const SizedBox(height: 8),
                  _DetailSection(
                    title: 'Recomendaciones de aprovechamiento',
                    icon: Icons.compost_outlined,
                    children: [
                      if (product.recommendations.isEmpty)
                        const Text(
                          'No hay recomendaciones disponibles para esta categoría.',
                        ),
                      for (final recommendation in product.recommendations)
                        _DetailValue(
                          recommendation['titulo'] as String? ?? '',
                          recommendation['descripcion'] as String? ?? '',
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _formatDate(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/'
      '${value.month.toString().padLeft(2, '0')}/${value.year}';
}

class _PublicationMetric extends StatelessWidget {
  const _PublicationMetric({
    required this.label,
    required this.value,
    required this.icon,
    this.unit,
  });

  final String label;
  final String value;
  final String? unit;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      color: AppColors.primarySurface,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.primaryDark),
            const SizedBox(height: 8),
            Text(label, style: text.labelLarge),
            const SizedBox(height: 4),
            Text(
              value,
              style: text.titleLarge?.copyWith(color: AppColors.primaryDark),
            ),
            if (unit case final label?) Text(label, style: text.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColors.primaryDark),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
            ],
          ),
          ...children,
        ],
      ),
    ),
  );
}

class _DetailValue extends StatelessWidget {
  const _DetailValue(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      Text(value, style: Theme.of(context).textTheme.bodyMedium),
    ],
  );
}
