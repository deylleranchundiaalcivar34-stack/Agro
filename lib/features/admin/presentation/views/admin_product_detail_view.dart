import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../data/models/admin_product.dart';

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
    final uri = Uri.tryParse(url ?? '');
    final fallback = Container(
      width: width,
      height: height,
      color: AppColors.primarySurface,
      child: const Icon(Icons.image_outlined, color: AppColors.primaryDark),
    );
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return fallback;
    }
    return Image.network(
      uri.toString(),
      width: width,
      height: height,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

/// Presenta los datos autorizados sin controles de comercio o modificación.
class AdminProductDetailView extends StatelessWidget {
  const AdminProductDetailView({super.key, required this.product});
  final AdminProduct product;
  String date(DateTime? d) => d == null
      ? 'No disponible'
      : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AgroPageAppBar(
      title: 'Detalle de publicación',
      onBack: () => Navigator.of(context).pop(),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(product.name, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        if (product.photos.isEmpty)
          const AdminProductImage(width: 160, height: 120)
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final photo in product.photos)
                AdminProductImage(url: photo, width: 140, height: 110),
            ],
          ),
        const SizedBox(height: 16),
        if (product.description?.trim().isNotEmpty == true)
          Text('Descripción: ${product.description}'),
        Text(
          'Productor: ${product.producer.isEmpty ? 'No disponible' : product.producer}',
        ),
        Text('Categoría: ${product.category}'),
        Text('Cantidad: ${product.amount}'),
        if (!product.organic && product.price != null)
          Text('Precio: \$${product.price!.toStringAsFixed(2)}'),
        Text('Cosecha: ${date(product.harvest)}'),
        Text('Registro: ${date(product.registered)}'),
        Text('Fase: ${product.phase}'),
        Text('Visibilidad comercial: ${product.visibility}'),
        if (product.organic)
          const Text(
            'Aprovechamiento orgánico: publicación fuera del catálogo de ventas.',
          ),
        // El texto original y las recomendaciones mantienen secciones separadas.
        if (product.organic) ...[
          const SizedBox(height: 16),
          Text(
            'Recomendaciones de aprovechamiento',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (product.recommendations.isEmpty)
            const Text(
              'No hay recomendaciones disponibles para esta categoría.',
            )
          else
            for (final recommendation in product.recommendations)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recommendation['titulo'] as String? ?? '',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(recommendation['descripcion'] as String? ?? ''),
                  ],
                ),
              ),
        ],
      ],
    ),
  );
}
